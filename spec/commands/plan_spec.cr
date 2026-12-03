require "../spec_helper"

# Sets every documented key to a distinctive value.
EVERY_KEY_CONFIG = <<-YAML
  service: planned-service
  strategy: blue_green
  image: root.test/app:1
  servers:
    web:
      hosts: [web-host.test]
      image: role.test/app:2
      managed: true
      cmd: role-command
      stop_timeout: 4101
      proxy:
        host: public-name.test
        ssl: true
        app_port: 4102
        path: /public-path
        redirect_hosts: [redirect-name.test]
        healthcheck:
          path: /health-path
          interval: 4103
          timeout: 4104
          retries: 4105
          required_successes: 4106
          probe_image: probe.test/probe:3
    legacy:
      hosts: [legacy-host.test]
      managed: false
      units: [operator-owned.service]
  proxy:
    image: caddy.test/caddy:4
    http_port: 4107
    https_port: 4108
    data_dir: /caddy-data
    drain_timeout: 4109
    redact_request_logs: true
  registry:
    server: login.test
    username: registry-user
    password: [LOGIN_PASSWORD_VARIABLE]
  env:
    clear:
      APP_CLEAR: app-clear-value
    secret: [APP_ENV_SECRET]
  ssh:
    user: ssh-user
    port: 4110
    keys: [/ssh-key-path]
    proxy_jump: jump-host.test
    connect_timeout: 4111
    keepalive: false
    keepalive_interval: 4112
  boot:
    limit: 4113
    wait: 4114
  transfer:
    mode: incremental
  accessories:
    alpha:
      image: accessory.test/alpha:5
      host: accessory-host.test
      port: "4115:4116"
      volumes: ["accessory-volume:/accessory-mount"]
      cmd: accessory-command
      network: accessory-network
      depends_on: accessory-dependency
      env:
        clear:
          ACCESSORY_CLEAR: accessory-clear-value
        secret: [ACCESSORY_ENV_SECRET]
      secrets: [ACCESSORY_FILE_SECRET]
      ready:
        tcp: [4117]
        timeout: 4118
        interval: 4119
        retries: 4120
    beta:
      image: accessory.test/beta:6
      ready:
        cmd: [ready-command, ready-argument]
    gamma:
      image: accessory.test/gamma:7
      ready:
        http:
          path: /ready-path
          port: 4121
  volumes: ["app-volume:/app-mount"]
  ports: ["4122:4123"]
  hooks:
    pre_deploy: pre-deploy-command
    post_deploy: post-deploy-command
    remote:
      before_transfer:
        - command: before-transfer-command
          roles: [before-transfer-role]
      after_transfer:
        - command: after-transfer-command
          roles: [after-transfer-role]
      after_upload:
        - command: after-upload-command
          roles: [after-upload-role]
      before_start:
        - command: before-start-command
          roles: [before-start-role]
      after_start:
        - command: after-start-command
          roles: [after-start-role]
      before_switch:
        - command: before-switch-command
          roles: [before-switch-role]
      after_switch:
        - command: after-switch-command
          roles: [after-switch-role]
      after_deploy:
        - command: after-deploy-command
          roles: [after-deploy-role]
  files:
    - source: file-source.ecr
      destination: /file-destination
      template: true
      roles: [file-role]
  assets:
    host: assets-host.test
    command: assets-command
    output_dir: /assets-output
    retain_releases: 4124
    compression: false
  YAML

# The labelled text each key of EVERY_KEY_CONFIG must produce. A bare value could
# match another key's output, so every path needs its own entry.
EXPECTED_OUTPUT = {
  "service"                                        => "service:   planned-service",
  "strategy"                                       => "strategy:  blue_green",
  "image"                                          => "image:     root.test/app:1",
  "servers.*.hosts"                                => "    hosts:    web-host.test",
  "servers.*.image"                                => "  web (managed)  image=role.test/app:2",
  "servers.*.managed"                              => "  legacy (unmanaged)",
  "servers.*.cmd"                                  => "    cmd:      role-command",
  "servers.*.stop_timeout"                         => "    stop_timeout: 4101s",
  "servers.*.units"                                => "    units:    operator-owned.service",
  "servers.*.proxy.host"                           => "    proxy:    host=public-name.test",
  "servers.*.proxy.ssl"                            => " ssl=true",
  "servers.*.proxy.app_port"                       => " app_port=4102",
  "servers.*.proxy.path"                           => " path=/public-path",
  "servers.*.proxy.redirect_hosts"                 => " redirects=redirect-name.test",
  "servers.*.proxy.healthcheck.path"               => " health=/health-path",
  "servers.*.proxy.healthcheck.interval"           => "    health:   interval=4103s",
  "servers.*.proxy.healthcheck.timeout"            => " timeout=4104s",
  "servers.*.proxy.healthcheck.retries"            => " retries=4105",
  "servers.*.proxy.healthcheck.required_successes" => " required_successes=4106",
  "servers.*.proxy.healthcheck.probe_image"        => " probe_image=probe.test/probe:3",
  "proxy.image"                                    => "caddy:     image=caddy.test/caddy:4",
  "proxy.http_port"                                => " http_port=4107",
  "proxy.https_port"                               => " https_port=4108",
  "proxy.data_dir"                                 => " data_dir=/caddy-data",
  "proxy.drain_timeout"                            => " drain_timeout=4109s",
  "proxy.redact_request_logs"                      => " redact_request_logs=true",
  "registry.server"                                => "registry:  login.test",
  "registry.username"                              => "login:     username=registry-user",
  "registry.password"                              => " password_env=LOGIN_PASSWORD_VARIABLE",
  "env.clear"                                      => "  clear:    APP_CLEAR=app-clear-value",
  "env.secret"                                     => "  secrets:  APP_ENV_SECRET",
  "ssh.user"                                       => "ssh user:  ssh-user",
  "ssh.port"                                       => "ssh:       port=4110",
  "ssh.keys"                                       => " keys=/ssh-key-path",
  "ssh.proxy_jump"                                 => " proxy_jump=jump-host.test",
  "ssh.connect_timeout"                            => " connect_timeout=4111s",
  "ssh.keepalive"                                  => " keepalive=false",
  "ssh.keepalive_interval"                         => " keepalive_interval=4112s",
  "boot.limit"                                     => "limit=4113",
  "boot.wait"                                      => " wait=4114",
  "transfer.mode"                                  => "transfer:  incremental",
  "accessories.*.image"                            => "  alpha  image=accessory.test/alpha:5",
  "accessories.*.host"                             => " host=accessory-host.test",
  "accessories.*.port"                             => " port=4115:4116",
  "accessories.*.volumes"                          => "    volumes:  accessory-volume:/accessory-mount",
  "accessories.*.cmd"                              => "    cmd:      (set)",
  "accessories.*.network"                          => " network=accessory-network",
  "accessories.*.depends_on"                       => " depends_on=accessory-dependency",
  "accessories.*.env.clear"                        => "    env.clear:  ACCESSORY_CLEAR",
  "accessories.*.env.secret"                       => "    env.secret:  ACCESSORY_ENV_SECRET",
  "accessories.*.secrets"                          => "    secrets:  ACCESSORY_FILE_SECRET",
  "accessories.*.ready.tcp"                        => "    readiness:  tcp:4117",
  "accessories.*.ready.timeout"                    => "    probe:    timeout=4118s",
  "accessories.*.ready.interval"                   => " interval=4119s",
  "accessories.*.ready.retries"                    => " retries=4120",
  "accessories.*.ready.cmd"                        => "    readiness:  cmd:ready-command ready-argument",
  "accessories.*.ready.http.path"                  => "    readiness:  http:/ready-path:",
  "accessories.*.ready.http.port"                  => "http:/ready-path:4121",
  "volumes"                                        => "    volumes:  app-volume:/app-mount",
  "ports"                                          => "    ports:    4122:4123",
  "hooks.pre_deploy"                               => "  pre_deploy:  pre-deploy-command",
  "hooks.post_deploy"                              => "  post_deploy: post-deploy-command",
  "files.source"                                   => "  file-source.ecr ->",
  "files.destination"                              => "-> /file-destination",
  "files.template"                                 => "/file-destination (template)",
  "files.roles"                                    => " roles=file-role",
  "assets.host"                                    => "  host:            assets-host.test",
  "assets.command"                                 => "  command:         assets-command",
  "assets.output_dir"                              => "  output_dir:      /assets-output",
  "assets.retain_releases"                         => "  retain_releases: 4124",
  "assets.compression"                             => "  compression:     false",
}

# Documented keys that `plan` deliberately does not show, with the reason.
# `docs/reference/cli.md` lists them too.
NOT_SHOWN = {
  "build" => "reserved: the loader rejects every config that sets it",
}

# Where each loader key list applies.
KEY_LIST_PREFIXES = {
  "ROOT_KEYS"           => [""],
  "BUILD_KEYS"          => ["build."],
  "SERVER_KEYS"         => ["servers.*."],
  "SERVER_PROXY_KEYS"   => ["servers.*.proxy."],
  "HEALTHCHECK_KEYS"    => ["servers.*.proxy.healthcheck."],
  "PROXY_KEYS"          => ["proxy."],
  "REGISTRY_KEYS"       => ["registry."],
  "ENV_KEYS"            => ["env.", "accessories.*.env."],
  "SSH_KEYS"            => ["ssh."],
  "BOOT_KEYS"           => ["boot."],
  "TRANSFER_KEYS"       => ["transfer."],
  "ACCESSORY_KEYS"      => ["accessories.*."],
  "READINESS_KEYS"      => ["accessories.*.ready."],
  "READINESS_HTTP_KEYS" => ["accessories.*.ready.http."],
  "HOOKS_KEYS"          => ["hooks."],
  "REMOTE_HOOKS_KEYS"   => ["hooks.remote."],
  "FILE_SYNC_KEYS"      => ["files."],
  "ASSETS_KEYS"         => ["assets."],
  "REMOTE_HOOK_KEYS"    => Meridian::Config::Loader::REMOTE_HOOKS_KEYS.map { |phase| "hooks.remote.#{phase}." }.to_a,
}

# Every key path the loader accepts. A new key or key list shows up here without
# touching this spec.
private def documented_key_paths : Array(String)
  {% begin %}
    {
      {% for name in Meridian::Config::Loader.constants.select(&.ends_with?("_KEYS")) %}
        {{ name.stringify }} => Meridian::Config::Loader::{{ name }}.to_a,
      {% end %}
    }.flat_map do |name, keys|
      KEY_LIST_PREFIXES[name].flat_map { |prefix| keys.map { |key| "#{prefix}#{key}" } }
    end
  {% end %}
end

private def config_leaves(node : YAML::Any, path : String = "") : Array({String, YAML::Any})
  case raw = node.raw
  when Hash
    raw.flat_map do |key, value|
      segment = path.in?("servers", "accessories") ? "*" : key.as_s
      config_leaves(value, path.empty? ? segment : "#{path}.#{segment}")
    end
  when Array
    raw.flat_map { |value| config_leaves(value, path) }
  else
    [{path, node}]
  end
end

private def run_plan(content : String) : String
  output = IO::Memory.new
  config = load_config(content)
  Meridian::Commands::Plan.new(config, output: output).run
  output.to_s
end

describe "Meridian::Commands::Plan" do
  describe "#run" do
    it "renders header, single role, and placeholder sections for a minimal config" do
      output = run_plan(MINIMAL_CONFIG)

      output.should contain("service:   myapp")
      output.should contain("strategy:  restart_in_place")
      output.should contain("image:     registry.example.com/myorg/myapp")
      output.should contain("transfer:  registry")
      output.should contain("ssh user:  deploy")
      output.should contain("registry:  registry.example.com")

      output.should contain("roles:")
      output.should contain("web (managed)")
      output.should contain("hosts:    192.168.1.10")

      output.should contain("clear:    RAILS_ENV=production")
      output.should contain("secrets:  (none)")
      output.should contain("files: (none)")
      output.should contain("hooks: (none)")
      output.should contain("assets: (none)")
      output.should contain("accessories: (none)")
    end

    it "renders the assets block and reflects the compression flag" do
      content = <<-YAML
        service: myapp
        image: registry.example.com/myorg/myapp
        servers:
          web:
            hosts:
              - 192.168.1.10
            proxy:
              host: myapp.example.com
        assets:
          host: static.example.com
          command: bin/build-assets
          output_dir: /app/public/assets
        YAML

      output = run_plan(content)
      output.should contain("assets:")
      output.should contain("host:            static.example.com")
      output.should match(/compression:\s+true/)
    end

    it "reflects an explicit compression: false in the plan output" do
      content = <<-YAML
        service: myapp
        image: registry.example.com/myorg/myapp
        servers:
          web:
            hosts:
              - 192.168.1.10
            proxy:
              host: myapp.example.com
        assets:
          host: static.example.com
          command: bin/build-assets
          output_dir: /app/public/assets
          compression: false
        YAML

      output = run_plan(content)
      output.should match(/compression:\s+false/)
    end

    it "renders every role, proxy line, sorted secrets, and accessory summary for a full config" do
      output = run_plan(FULL_CONFIG)

      output.should contain("transfer:  registry")
      output.should contain("strategy:  blue_green")
      output.should contain("web (managed)")
      output.should contain("hosts:    192.168.1.10, 192.168.1.11")
      output.should contain("proxy:    host=myapp.example.com ssl=true app_port=3000 health=/health")
      output.should contain("workers (managed)")
      output.should contain("cmd:      bin/sidekiq")

      output.should contain("secrets:  DATABASE_URL, SECRET_KEY_BASE")

      output.should contain("accessories:")
      output.should contain("db  image=docker.io/library/postgres:16 host=192.168.1.20 port=5432:5432")
      output.should contain("readiness:  cmd:pg_isready -q")
      output.should contain("volumes:  pgdata:/var/lib/postgresql/data")
      output.should contain("    secrets:  (none)\n    env.secret:  POSTGRES_PASSWORD\n")
    end

    it "surfaces an unresolved readiness contract for an unknown image with no port" do
      content = <<-YAML
        service: myapp
        image: example.com/myapp
        servers:
          web:
            hosts:
              - 192.168.1.10
        accessories:
          widget:
            image: registry.example.com/acme/widget:1
            host: 192.168.1.20
        YAML

      output = IO::Memory.new
      message = "accessory 'widget': cannot infer readiness from image 'registry.example.com/acme/widget:1'; declare an explicit `ready:` block"
      expect_raises(Meridian::Config::ValidationError, message) do
        Meridian::Commands::Plan.new(load_config(content), output: output).run
      end
      output.to_s.should contain("readiness:  UNRESOLVED: #{message}")
      output.to_s.should contain("check:         meridian check")
    end

    it "shows volumes and ports on every managed role they apply to" do
      config = FULL_CONFIG + <<-YAML


          volumes:
            - data:/app/data
            - cache:/app/cache
          ports:
            - "127.0.0.1:9000:9000"
        YAML
      lines = "    volumes:  data:/app/data, cache:/app/cache\n    ports:    127.0.0.1:9000:9000\n"

      output = run_plan(config)
      output.should match(/web \(managed\)[^(]*#{Regex.escape(lines)}  workers \(managed\)[^(]*#{Regex.escape(lines)}/)
      run_plan(MINIMAL_CONFIG).should contain("    volumes:  (none)\n    ports:    (none)\n")
      run_plan(EVERY_KEY_CONFIG).scan("app-volume").size.should eq(1)
    end

    it "shows which roles run each remote hook" do
      output = run_plan(MINIMAL_CONFIG + <<-YAML)


          hooks:
            remote:
              before_start:
                - command: bin/migrate
                  roles: [web, workers]
                - command: bin/everywhere
                - command: bin/nowhere
                  roles: []
        YAML

      output.should contain <<-TEXT
          before_start:
            - bin/migrate
              roles: web, workers
            - bin/everywhere
              roles: all roles
            - bin/nowhere
              roles: (none)
        TEXT
    end

    it "separates an accessory's mounted secrets from its environment secrets" do
      run_plan(EVERY_KEY_CONFIG).should contain(
        "    secrets:  ACCESSORY_FILE_SECRET\n    env.secret:  ACCESSORY_ENV_SECRET\n"
      )
    end

    it "shows the value of every key the loader accepts" do
      leaves = config_leaves(YAML.parse(EVERY_KEY_CONFIG))
      covered = leaves.map(&.first)
      unset = documented_key_paths.reject do |path|
        NOT_SHOWN.has_key?(path.split('.').first) || covered.any? { |leaf| leaf == path || leaf.starts_with?("#{path}.") }
      end
      unset.should be_empty

      output = run_plan(EVERY_KEY_CONFIG)
      missing = documented_key_paths.reject do |path|
        next true if NOT_SHOWN.has_key?(path.split('.').first)
        # Section keys are covered by the keys below them.
        next true if documented_key_paths.any?(&.starts_with?("#{path}."))
        if match = path.match(/\Ahooks\.remote\.(\w+)\.(command|roles)\z/)
          name = match[1].tr("_", "-")
          next output.includes?("  #{match[1]}:\n    - #{name}-command\n      roles: #{name}-role\n")
        end
        EXPECTED_OUTPUT[path]?.try { |text| output.includes?(text) }
      end
      missing.should be_empty
    end

    it "does not print an accessory's command or environment values" do
      output = run_plan(EVERY_KEY_CONFIG)
      output.should_not contain("accessory-command")
      output.should_not contain("accessory-clear-value")
    end

    it "shows volumes and ports that no managed role uses" do
      output = run_plan(<<-YAML)
        service: myapp
        image: example.com/myapp:1
        servers:
          web:
            hosts: [web.test]
            managed: false
            units: [myapp.service]
        volumes: ["data:/data"]
        ports: ["9000:9000"]
        YAML
      output.should contain("  volumes:  data:/data (no managed role uses them)\n  ports:    9000:9000 (no managed role uses them)\n")
    end

    it "deduplicates and sorts secret names" do
      content = <<-YAML
        service: myapp
        image: example.com/myapp
        servers:
          web:
            hosts:
              - 192.168.1.10
        env:
          secret:
            - ZEBRA
            - DATABASE_URL
            - DATABASE_URL
            - ALPHA
        YAML

      output = run_plan(content)
      output.should contain("secrets:  ALPHA, DATABASE_URL, ZEBRA")
    end

    it "labels the transfer mode for stream and incremental modes" do
      stream = <<-YAML
        service: myapp
        image: example.com/myapp
        servers:
          web:
            hosts:
              - 192.168.1.10
        transfer:
          mode: stream
        YAML

      incremental = stream.sub("stream", "incremental")

      run_plan(stream).should contain("transfer:  stream")
      run_plan(incremental).should contain("transfer:  incremental")
    end

    it "renders recreate as the effective strategy" do
      content = <<-YAML
        service: myapp
        strategy: recreate
        image: example.com/myapp
        servers:
          web:
            hosts: [prod.example.com]
            proxy:
              host: myapp.example.com
        YAML

      run_plan(content).should contain("strategy:  recreate")
    end

    it "marks unmanaged roles and lists their units without a proxy line" do
      content = <<-YAML
        service: myapp
        image: example.com/myapp
        servers:
          web:
            hosts:
              - 192.168.1.50
          legacy:
            hosts:
              - 192.168.1.50
            managed: false
            units:
              - legacy-app.service
              - legacy-worker.service
        YAML

      output = run_plan(content)
      output.should contain("legacy (unmanaged)")
      output.should contain("units:    legacy-app.service, legacy-worker.service")
      output.should_not contain("proxy:")
      output.should contain("stop_timeout: 30s")
      output.scan("stop_timeout:").size.should eq(1)
    end

    it "shows the effective stop_timeout per managed role, defaults included" do
      output = run_plan(FULL_CONFIG)

      output.should match(/web \(managed\).*?stop_timeout: 10s/m)
      output.should match(/workers \(managed\).*?stop_timeout: 30s/m)
    end

    it "shows an explicit stop_timeout" do
      output = run_plan(FULL_CONFIG.sub("cmd: bin/sidekiq", "cmd: bin/sidekiq\n      stop_timeout: 40"))

      output.should match(/workers \(managed\).*?stop_timeout: 40s/m)
    end

    it "never prints secret values, only their names" do
      content = <<-YAML
        service: myapp
        image: example.com/myapp
        servers:
          web:
            hosts:
              - 192.168.1.10
        env:
          clear:
            RAILS_ENV: production
          secret:
            - SUPER_SECRET_VALUE
        YAML

      output = run_plan(content)
      output.should contain("secrets:  SUPER_SECRET_VALUE")
      output.should contain("clear:    RAILS_ENV=production")
    end
  end
end

describe "meridian plan CLI" do
  it "renders the plan without contacting any host" do
    runner = FakeSSHRunner.new
    executor = Meridian::SSH::Executor.new(
      runner: runner,
      streaming_runner: FakeSSHStreamingRunner.new,
    )
    path = write_config(MINIMAL_CONFIG)

    result = run_cli(["plan", "--config", path], ssh_executor: executor)

    result.exit_code.should eq(0)
    result.output.should contain("service:   myapp")
    runner.invocations.should be_empty
  end

  it "prints the full plan, then fails with the unresolved readiness message" do
    runner = FakeSSHRunner.new
    path = write_config(MINIMAL_CONFIG + <<-YAML)


        accessories:
          widget:
            image: registry.example.com/acme/widget:1
          gadget:
            image: registry.example.com/acme/gadget:1
      YAML

    result = run_cli(["plan", "--config", path], ssh_executor: Meridian::SSH::Executor.new(runner: runner))

    result.exit_code.should eq(1)
    result.output.should end_with <<-TEXT
        check:         meridian check reports remote manifest collisions
      accessory 'widget': cannot infer readiness from image 'registry.example.com/acme/widget:1'; declare an explicit `ready:` block
      accessory 'gadget': cannot infer readiness from image 'registry.example.com/acme/gadget:1'; declare an explicit `ready:` block

      TEXT
    runner.invocations.should be_empty
  end

  it "returns non-zero and prints the loader error when the file is missing" do
    result = run_cli(["plan", "--config", "/definitely/does/not/exist.yml"])

    result.exit_code.should eq(1)
    result.output.downcase.should contain("no such file")
  end

  it "returns non-zero for invalid YAML and propagates the loader message" do
    path = write_config("service: myapp\nimage: example.com/myapp\n")

    result = run_cli(["plan", "--config", path])

    result.exit_code.should eq(1)
    result.output.should contain("servers")
  end

  it "returns non-zero and names the role when a non-web role is proxied" do
    path = write_config(PROXIED_NON_WEB_ROLE_CONFIG)

    result = run_cli(["plan", "--config", path])

    result.exit_code.should eq(1)
    result.output.should contain("servers.admin.proxy")
    result.output.should_not contain("service:   myapp")
  end
end
