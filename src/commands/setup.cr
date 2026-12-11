module Meridian
  module Commands
    class Setup < Base
      # `is-active` prints one of these for a service that is not running. An
      # empty answer means systemd could not be asked.
      STOPPED_STATES = {"inactive", "failed", "unknown"}

      def initialize(config : Config::DeployConfig, @proxy_manager : Proxy::Manager, **options)
        super(config, **options)
      end

      def run(force : Bool = false) : Bool
        unless force || confirm_restart?
          output.puts "Aborted. Nothing was changed. Rerun with --force to restart the shared Caddy without asking."
          return false
        end

        @proxy_manager.setup
        true
      end

      private def confirm_restart? : Bool
        affected = services_behind_caddy
        return true if affected.empty?

        affected.each do |host, services|
          output.puts "[#{host}] The shared Caddy will be restarted. Every app behind it is briefly unreachable."
          output.puts "[#{host}] Other registered services: #{services.empty? ? "none found" : services.join(", ")}"
        end
        interactive? && confirm?("Restart the shared Caddy on #{affected.keys.join(", ")}?")
      end

      # Piped or closed stdin never consents; automation has to pass --force.
      private def interactive? : Bool
        stdin = @input
        !stdin.is_a?(IO::FileDescriptor) || (!stdin.closed? && stdin.tty?)
      end

      # Other registered services per web host that already has Caddy. Read-only.
      # Any failure raises: an unanswered probe must not pass as "no Caddy".
      private def services_behind_caddy : Hash(String, Array(String))
        hosts = begin
          hosts_for_role("web").uniq
        rescue ex : ArgumentError
          raise Proxy::SetupFailed.new(ex.message || "No hosts configured for role: web")
        end
        # Proxy::Manager#setup rejects this too, but only after the question.
        raise Proxy::SetupFailed.new("Missing proxy configuration for role: web") unless server_config("web").proxy
        begin
          hosts.select { |host| caddy_present?(host) }
            .to_h { |host| {host, other_service_manifests(host, strict: true).map(&.service).sort!} }
        rescue ex : SSH::CommandFailed | SSH::ConnectionError | ArgumentError
          raise Proxy::SetupFailed.new(
            "Could not check for an existing shared Caddy: #{ex.message}\n" \
            "Nothing was changed. Rerun with --force to skip this check."
          )
        end
      end

      private def caddy_present?(host : String) : Bool
        command = ["test", "-f", File.join(Quadlet::DIRECTORY, Proxy::Manager::PROXY_CONTAINER)]
        result = run_ssh(host, command)
        return true if result.exit_code.zero?
        raise ssh_command_failed(host, command, result) unless result.exit_code == 1

        command = ["systemctl", "--user", "is-active", Proxy::Manager::PROXY_SERVICE]
        result = run_ssh(host, command)
        return true if result.exit_code.zero?

        state = result.stdout.strip
        raise ssh_command_failed(host, command, result) if state.empty?
        !state.in?(STOPPED_STATES)
      end
    end
  end
end
