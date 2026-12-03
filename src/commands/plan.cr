module Meridian
  module Commands
    class Plan
      LABEL_WIDTH = 11

      @config : Config::DeployConfig
      @output : IO

      def initialize(@config : Config::DeployConfig, @output : IO = STDOUT)
      end

      # Raises after the full plan is printed when an accessory's readiness cannot
      # be resolved, because that accessory cannot be started either.
      def run : Nil
        plan = Deploy::Plan.from(@config)

        write_header(plan)
        @output.puts
        write_roles(plan)
        @output.puts
        write_env(plan)
        @output.puts
        write_files(plan)
        write_hooks(plan)
        write_assets(plan)
        write_accessories(plan)
        write_same_host_readiness

        unresolved = plan.accessories.compact_map(&.readiness_error)
        raise Config::ValidationError.new(unresolved.join("\n")) unless unresolved.empty?
      end

      private def write_header(plan : Deploy::Plan) : Nil
        write_field("service", plan.service)
        write_field("strategy", plan.strategy)
        write_field("image", plan.default_image)
        write_field("transfer", plan.transfer_mode.try(&.to_s.downcase) || "registry")
        write_field("ssh user", plan.ssh.user)
        write_field("ssh", format_ssh(plan.ssh))
        write_field("boot", "limit=#{plan.boot.limit} wait=#{plan.boot.wait}")
        if registry = plan.registry
          if server = registry.server
            write_field("registry", server)
          end
          write_field("login", "username=#{registry.username || "-"} password_env=#{registry.password.empty? ? "-" : registry.password.join(",")}")
        end
        write_field("caddy", format_caddy(plan.proxy))
      end

      private def format_ssh(ssh : Config::SSHConfig) : String
        parts = ["port=#{ssh.port}", "connect_timeout=#{ssh.connect_timeout}s", "keepalive=#{ssh.keepalive?}", "keepalive_interval=#{ssh.keepalive_interval}s"]
        parts << "keys=#{ssh.keys.join(",")}" unless ssh.keys.empty?
        if proxy_jump = ssh.proxy_jump
          parts << "proxy_jump=#{proxy_jump}"
        end
        parts.join(" ")
      end

      private def format_caddy(proxy : Config::ProxyConfig) : String
        "image=#{proxy.image || Defaults::PROXY_IMAGE} http_port=#{proxy.http_port} https_port=#{proxy.https_port} " \
        "data_dir=#{proxy.data_dir} drain_timeout=#{proxy.drain_timeout}s redact_request_logs=#{proxy.redact_request_logs?}"
      end

      private def write_roles(plan : Deploy::Plan) : Nil
        @output.puts "roles:"
        plan.roles.each do |role|
          marker = role.managed ? "managed" : "unmanaged"
          @output.puts "  #{role.name} (#{marker})  image=#{role.image}"
          @output.puts "    hosts:    #{role.hosts.empty? ? "(none)" : role.hosts.join(", ")}"
          if cmd = role.cmd
            @output.puts "    cmd:      #{cmd}"
          end
          unless role.units.empty?
            @output.puts "    units:    #{role.units.join(", ")}"
          end
          if proxy = role.proxy
            @output.puts "    proxy:    #{format_proxy(proxy)}"
            @output.puts "    health:   #{format_healthcheck(proxy.healthcheck)}"
          end
          if stop_timeout = role.stop_timeout
            @output.puts "    stop_timeout: #{stop_timeout}s"
          end
          # Unmanaged units are operator-owned, so these do not apply to them.
          if role.managed
            @output.puts "    volumes:  #{format_list(plan.volumes)}"
            @output.puts "    ports:    #{format_list(plan.ports)}"
          end
        end
        if plan.roles.none?(&.managed)
          @output.puts "  volumes:  #{format_list(plan.volumes)} (no managed role uses them)"
          @output.puts "  ports:    #{format_list(plan.ports)} (no managed role uses them)"
        end
      end

      private def format_proxy(proxy : Config::ServerProxyConfig) : String
        parts = [] of String
        parts << "host=#{proxy.host || "-"}"
        parts << "ssl=#{proxy.ssl?}"
        parts << "app_port=#{proxy.app_port}"
        parts << "health=#{proxy.healthcheck.path}"
        if path = proxy.path
          parts << "path=#{path}"
        end
        unless proxy.redirect_hosts.empty?
          parts << "redirects=#{proxy.redirect_hosts.join(",")}"
        end
        parts.join(" ")
      end

      private def format_healthcheck(healthcheck : Config::HealthcheckConfig) : String
        "interval=#{healthcheck.interval}s timeout=#{healthcheck.timeout}s retries=#{healthcheck.retries} " \
        "required_successes=#{healthcheck.required_successes} probe_image=#{healthcheck.probe_image}"
      end

      private def format_list(values : Array(String)) : String
        values.empty? ? "(none)" : values.join(", ")
      end

      private def format_env(env : Hash(String, String)) : String
        format_list(env.map { |key, value| "#{key}=#{value}" })
      end

      private def write_env(plan : Deploy::Plan) : Nil
        @output.puts "env:"
        @output.puts "  clear:    #{format_env(plan.clear_env)}"
        @output.puts "  secrets:  #{format_list(plan.secrets)}"
      end

      private def write_files(plan : Deploy::Plan) : Nil
        if plan.files.empty?
          @output.puts "files: (none)"
          return
        end

        @output.puts "files:"
        plan.files.each do |file|
          suffix = file.template ? " (template)" : ""
          roles = file.roles.try { |entries| " roles=#{entries.join(",")}" } || ""
          @output.puts "  #{file.source} -> #{file.destination}#{suffix}#{roles}"
        end
      end

      private def write_hooks(plan : Deploy::Plan) : Nil
        if plan.hooks.empty?
          @output.puts "hooks: (none)"
          return
        end

        @output.puts "hooks:"
        if pre = plan.hooks.pre_deploy
          @output.puts "  pre_deploy:  #{pre}"
        end
        if post = plan.hooks.post_deploy
          @output.puts "  post_deploy: #{post}"
        end
        plan.hooks.remote.each do |(phase, entries)|
          @output.puts "  #{phase}:"
          entries.each do |entry|
            @output.puts "    - #{entry.command}"
            @output.puts "      roles: #{entry.roles.try { |roles| format_list(roles) } || "all roles"}"
          end
        end
      end

      private def write_assets(plan : Deploy::Plan) : Nil
        unless assets = plan.assets
          @output.puts "assets: (none)"
          return
        end

        @output.puts "assets:"
        @output.puts "  host:            #{assets.host}"
        @output.puts "  command:         #{assets.command}"
        @output.puts "  output_dir:      #{assets.output_dir}"
        @output.puts "  retain_releases: #{assets.retain_releases}"
        @output.puts "  compression:     #{assets.compression}"
      end

      private def write_accessories(plan : Deploy::Plan) : Nil
        if plan.accessories.empty?
          @output.puts "accessories: (none)"
          return
        end

        @output.puts "accessories:"
        plan.accessories.each do |accessory|
          parts = [] of String
          parts << "image=#{accessory.image || "-"}"
          parts << "host=#{accessory.host || "-"}"
          if port = accessory.port
            parts << "port=#{port}"
          end
          if network = accessory.network
            parts << "network=#{network}"
          end
          if depends_on = accessory.depends_on
            parts << "depends_on=#{depends_on}"
          end
          @output.puts "  #{accessory.name}  #{parts.join(" ")}"
          if readiness = accessory.readiness
            @output.puts "    readiness:  #{readiness.summary}"
            @output.puts "    probe:    timeout=#{readiness.timeout}s interval=#{readiness.interval}s retries=#{readiness.retries}"
          else
            @output.puts "    readiness:  UNRESOLVED: #{accessory.readiness_error}"
          end
          # Accessory commands and env values often carry inline credentials.
          @output.puts "    cmd:      (set)" if accessory.cmd
          unless accessory.volumes.empty?
            @output.puts "    volumes:  #{accessory.volumes.join(", ")}"
          end
          unless accessory.clear_env_names.empty?
            @output.puts "    env.clear:  #{accessory.clear_env_names.join(", ")}"
          end
          @output.puts "    secrets:  #{format_list(accessory.secrets)}"
          @output.puts "    env.secret:  #{format_list(accessory.env_secrets)}"
        end
      end

      private def write_same_host_readiness : Nil
        manifest = Runtime::ServiceManifest.from_config(@config)
        @output.puts "same-host:"
        @output.puts "  service:       #{manifest.service}"
        @output.puts "  state:         #{Runtime::Paths.service_directory(@config.service)}"
        @output.puts "  active_color:  #{manifest.active_color_path}"
        @output.puts "  manifest:      #{Runtime::Paths.manifest_file(@config.service)}"
        @output.puts "  proxy_network: #{Runtime::Paths::SHARED_PROXY_NETWORK}"
        @config.servers.each do |role, server|
          @output.puts "  networks[#{role}]: #{@config.app_networks(server).join(", ")}"
        end
        if manifest.proxy_routes.empty?
          @output.puts "  routes:        (none)"
        else
          @output.puts "  routes:        #{manifest.proxy_routes.map(&.display).join(", ")}"
        end
        @output.puts "  check:         meridian check reports remote manifest collisions"
      end

      private def write_field(label : String, value : String) : Nil
        @output.puts "#{(label + ":").ljust(LABEL_WIDTH)}#{value}"
      end
    end
  end
end
