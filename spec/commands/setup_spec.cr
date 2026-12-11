require "../spec_helper"

SETUP_CONFIG = <<-YAML
  service: myapp
  image: registry.example.com/myorg/myapp

  servers:
    web:
      hosts:
        - 192.168.1.10
        - 192.168.1.11
      proxy:
        host: myapp.example.com
    workers:
      hosts:
        - 192.168.1.12
  YAML

CADDY_QUADLET_PROBE = "test -f .config/containers/systemd/meridian-caddy.container"
CADDY_STATE_PROBE   = "systemctl --user is-active meridian-caddy.service"

# Answers the two Caddy probes and the manifest listing per host; every other
# command succeeds, so a real Proxy::Manager can run against it.
class FakeCaddyHosts < FakeSSHRunner
  property quadlet = {} of String => Meridian::SSH::Result
  property state = {} of String => Meridian::SSH::Result
  property manifests = {} of String => Meridian::SSH::Result

  def run(command : String, args : Array(String), input : String? = nil) : Meridian::SSH::Result
    super
    invocation = invocations.last
    host = invocation.host || ""
    case remote = invocation.remote_command || ""
    when CADDY_QUADLET_PROBE
      quadlet[host]? || ssh_fail(1)
    when CADDY_STATE_PROBE
      state[host]? || ssh_fail(3, "inactive\n")
    else
      remote.includes?("-name manifest.json") ? manifests[host]? || ssh_ok : ssh_ok
    end
  end

  def mutating_commands : Array(String)
    remote_commands_for(self).reject do |remote|
      remote.in?(CADDY_QUADLET_PROBE, CADDY_STATE_PROBE) || remote.includes?("-name manifest.json")
    end
  end
end

# Records how many mutating commands had run when the question was answered.
class AnswerObserver < IO::Memory
  getter mutations_at_answer : Int32? = nil
  getter reads = 0

  def initialize(answer : String, @hosts : FakeCaddyHosts)
    super(answer.to_slice)
  end

  def gets(chomp = true) : String?
    @reads += 1
    @mutations_at_answer ||= @hosts.mutating_commands.size
    super
  end
end

def manifest_line(service : String) : String
  Meridian::Runtime::ServiceManifest.from_config(
    load_config(SETUP_CONFIG.sub("service: myapp", "service: #{service}"))
  ).to_json + "\n"
end

# Runs the CLI with the real proxy manager and checks that nothing but the
# probes reached a host.
def expect_untouched(hosts : FakeCaddyHosts, result : CLIResult) : Nil
  result.exit_code.should eq(1)
  hosts.mutating_commands.should be_empty
  hosts.invocations.compact_map(&.input).should be_empty
end

def run_setup(hosts : FakeCaddyHosts, input : IO = IO::Memory.new(""), flags = [] of String, config = SETUP_CONFIG) : CLIResult
  run_cli(
    ["setup", "--config", write_config(config)] + flags,
    input: input,
    ssh_executor: Meridian::SSH::Executor.new(runner: hosts)
  )
end

SETUP_ABORTED = "Aborted. Nothing was changed. Rerun with --force to restart the shared Caddy without asking."

describe Meridian::Commands::Setup do
  it "sets up fresh hosts without asking" do
    hosts = FakeCaddyHosts.new
    # A piped stdin, as in scripts: fresh hosts must not need a terminal.
    result = IO.pipe { |reader, _| run_setup(hosts, reader) }

    result.exit_code.should eq(0)
    result.output.should_not contain("[y/N]")
    probes = [CADDY_QUADLET_PROBE, CADDY_STATE_PROBE]
    remote_commands_for(hosts).first(4).should eq(probes + probes)
    remote_commands_for(hosts).should contain("systemctl --user stop meridian-caddy.service")
  end

  it "aborts without changing anything when the answer is no" do
    hosts = FakeCaddyHosts.new
    hosts.quadlet["192.168.1.10"] = ssh_ok
    result = run_setup(hosts, IO::Memory.new("n\n"))

    expect_untouched(hosts, result)
    result.output.should contain(SETUP_ABORTED)
  end

  it "aborts with the --force hint at the end of input" do
    hosts = FakeCaddyHosts.new
    hosts.quadlet["192.168.1.10"] = ssh_ok
    result = run_setup(hosts)

    expect_untouched(hosts, result)
    result.output.should contain(SETUP_ABORTED)
  end

  it "aborts on a piped or closed stdin, even when it says yes" do
    {false, true}.each do |closed|
      IO.pipe do |reader, writer|
        writer.puts "yes"
        reader.close if closed
        hosts = FakeCaddyHosts.new
        hosts.quadlet["192.168.1.10"] = ssh_ok
        result = run_setup(hosts, reader)

        expect_untouched(hosts, result)
        result.output.should contain(SETUP_ABORTED)
      end
    end
  end

  it "probes every web host and asks once before changing anything" do
    hosts = FakeCaddyHosts.new
    hosts.quadlet["192.168.1.10"] = ssh_ok
    hosts.state["192.168.1.11"] = ssh_ok("active\n")
    answer = AnswerObserver.new("yes\n", hosts)
    result = run_setup(hosts, answer)

    result.exit_code.should eq(0)
    result.output.scan("Restart the shared Caddy on 192.168.1.10, 192.168.1.11? [y/N]").size.should eq(1)
    answer.reads.should eq(1)
    answer.mutations_at_answer.should eq(0)
    uploads = hosts.invocations.select(&.remote_command.==("cat > .config/containers/systemd/myapp.network"))
    uploads.map(&.host).should eq(["192.168.1.10", "192.168.1.11", "192.168.1.12"])
    remote_commands_for(hosts).count("systemctl --user stop meridian-caddy.service").should eq(2)
  end

  it "names only the hosts that already have Caddy and their other services" do
    hosts = FakeCaddyHosts.new
    hosts.quadlet["192.168.1.11"] = ssh_ok
    hosts.manifests["192.168.1.11"] = ssh_ok(manifest_line("wiki") + manifest_line("myapp") + manifest_line("blog"))
    result = run_setup(hosts, IO::Memory.new("n\n"))

    result.output.should contain("[192.168.1.11] The shared Caddy will be restarted.")
    result.output.should contain("[192.168.1.11] Other registered services: blog, wiki\n")
    result.output.should contain("Restart the shared Caddy on 192.168.1.11? [y/N]")
    result.output.should_not contain("192.168.1.10")
    # Strict: an unreadable manifest fails the listing instead of hiding a service.
    remote_commands_for(hosts).should contain(Process.quote_posix(Meridian::Runtime::ServiceManifest.list_command(strict: true)))
  end

  it "asks when only this service is registered" do
    hosts = FakeCaddyHosts.new
    hosts.quadlet["192.168.1.10"] = ssh_ok
    hosts.manifests["192.168.1.10"] = ssh_ok(manifest_line("myapp"))
    result = run_setup(hosts, IO::Memory.new("n\n"))

    expect_untouched(hosts, result)
    result.output.should contain("Other registered services: none found")
  end

  it "asks while the service is starting" do
    hosts = FakeCaddyHosts.new
    hosts.state["192.168.1.10"] = ssh_fail(3, "activating\n")
    result = run_setup(hosts, IO::Memory.new("n\n"))

    expect_untouched(hosts, result)
    result.output.should contain("Restart the shared Caddy on 192.168.1.10? [y/N]")
    result.output.should contain(SETUP_ABORTED)
  end

  it "does not ask for a failed or unknown service without a Quadlet" do
    hosts = FakeCaddyHosts.new
    hosts.state["192.168.1.10"] = ssh_fail(3, "failed\n")
    hosts.state["192.168.1.11"] = ssh_fail(4, "unknown\n")
    result = run_setup(hosts)

    result.exit_code.should eq(0)
    result.output.should_not contain("[y/N]")
  end

  it "stops before changing anything when the probe or a manifest is unreadable" do
    failures = {
      "SSH connection to deploy@192.168.1.11 failed"             => ->(hosts : FakeCaddyHosts) { hosts.quadlet["192.168.1.11"] = ssh_fail(255) },
      "Permission denied"                                        => ->(hosts : FakeCaddyHosts) { hosts.quadlet["192.168.1.11"] = ssh_fail(2, stderr: "Permission denied") },
      "Failed to connect to bus"                                 => ->(hosts : FakeCaddyHosts) { hosts.state["192.168.1.11"] = ssh_fail(1, stderr: "Failed to connect to bus") },
      "Invalid Meridian service manifest on 192.168.1.10"        => ->(hosts : FakeCaddyHosts) { hosts.manifests["192.168.1.10"] = ssh_ok("not json\n") },
      "Could not check for an existing shared Caddy: SSH connec" => ->(hosts : FakeCaddyHosts) { hosts.manifests["192.168.1.10"] = ssh_fail(255) },
      "find: unreadable"                                         => ->(hosts : FakeCaddyHosts) { hosts.manifests["192.168.1.10"] = ssh_fail(1, manifest_line("wiki"), "find: unreadable") },
    }

    failures.each do |message, fail|
      hosts = FakeCaddyHosts.new
      hosts.quadlet["192.168.1.10"] = ssh_ok
      fail.call(hosts)
      # Agreeing must not help: there is nothing reliable to agree to.
      result = run_setup(hosts, IO::Memory.new("y\n"))

      expect_untouched(hosts, result)
      result.output.should contain(message)
      result.output.should contain("Nothing was changed.")
      result.output.should_not contain("[y/N]")
    end
  end

  it "reports a web role without proxy before probing or asking" do
    hosts = FakeCaddyHosts.new
    hosts.quadlet["192.168.1.10"] = ssh_ok
    result = run_setup(hosts, IO::Memory.new("y\n"), config: SETUP_CONFIG.sub(/ +proxy:\n +host: myapp.example.com\n/, ""))

    result.exit_code.should eq(1)
    result.output.should contain("Missing proxy configuration for role: web")
    result.output.should_not contain("[y/N]")
    hosts.invocations.should be_empty
  end

  it "reports missing web hosts as a config error, not a failed probe" do
    hosts = FakeCaddyHosts.new
    result = run_cli(
      ["setup", "--config", write_config(SETUP_CONFIG.sub(/hosts:\n\s+- 192.168.1.10\n\s+- 192.168.1.11/, "hosts: []"))],
      ssh_executor: Meridian::SSH::Executor.new(runner: hosts)
    )

    result.exit_code.should eq(1)
    result.output.should contain("No hosts configured for role: web")
    result.output.should_not contain("--force")
    hosts.invocations.should be_empty
  end

  it "neither probes nor asks with --force" do
    hosts = FakeCaddyHosts.new
    hosts.quadlet["192.168.1.10"] = ssh_fail(255)
    hosts.manifests["192.168.1.10"] = ssh_ok("not json\n")
    result = run_setup(hosts, flags: ["--force"])

    result.exit_code.should eq(0)
    result.output.should_not contain("[y/N]")
    remote_commands_for(hosts).should_not contain(CADDY_QUADLET_PROBE)
    remote_commands_for(hosts).should contain("systemctl --user stop meridian-caddy.service")
  end

  it "reports whether setup ran" do
    config = load_config(SETUP_CONFIG)
    {"y\n" => true, "\n" => false}.each do |answer, ran|
      hosts = FakeCaddyHosts.new
      hosts.quadlet["192.168.1.10"] = ssh_ok
      manager = FakeProxyManager.new(config)
      command = Meridian::Commands::Setup.new(
        config,
        manager,
        ssh_executor: Meridian::SSH::Executor.new(runner: hosts),
        output: IO::Memory.new,
        input: IO::Memory.new(answer)
      )

      command.run.should eq(ran)
      manager.setup_calls.should eq(ran ? 1 : 0)
    end
  end
end
