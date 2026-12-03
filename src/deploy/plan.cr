module Meridian
  module Deploy
    record RolePlan,
      name : String,
      hosts : Array(String),
      image : String,
      managed : Bool,
      cmd : String?,
      units : Array(String),
      proxy : Config::ServerProxyConfig?,
      stop_timeout : Int32?

    record FilePlan,
      source : String,
      destination : String,
      template : Bool,
      roles : Array(String)?

    record AccessoryPlan,
      name : String,
      image : String?,
      host : String?,
      port : String?,
      network : String?,
      volumes : Array(String),
      cmd : String?,
      clear_env_names : Array(String),
      env_secrets : Array(String),
      secrets : Array(String),
      depends_on : String?,
      readiness : Config::AccessoryReadinessConfig?,
      readiness_error : String?

    record AssetsPlan,
      host : String,
      command : String,
      output_dir : String,
      retain_releases : Int32,
      compression : Bool

    record HooksPlan,
      pre_deploy : String?,
      post_deploy : String?,
      remote : Array({String, Array(Config::RemoteHookConfig)}) do
      def empty? : Bool
        pre_deploy.nil? && post_deploy.nil? && remote.empty?
      end
    end

    struct Plan
      getter service : String
      getter strategy : String
      getter default_image : String
      getter transfer_mode : Config::TransferMode?
      getter registry : Config::RegistryConfig?
      getter boot : Config::BootConfig
      getter ssh : Config::SSHConfig
      getter proxy : Config::ProxyConfig
      getter roles : Array(RolePlan)
      getter volumes : Array(String)
      getter ports : Array(String)
      getter clear_env : Hash(String, String)
      getter secrets : Array(String)
      getter hooks : HooksPlan
      getter files : Array(FilePlan)
      getter assets : AssetsPlan?
      getter accessories : Array(AccessoryPlan)

      def initialize(
        @service : String,
        @strategy : String,
        @default_image : String,
        @transfer_mode : Config::TransferMode?,
        @registry : Config::RegistryConfig?,
        @boot : Config::BootConfig,
        @ssh : Config::SSHConfig,
        @proxy : Config::ProxyConfig,
        @roles : Array(RolePlan),
        @volumes : Array(String),
        @ports : Array(String),
        @clear_env : Hash(String, String),
        @secrets : Array(String),
        @hooks : HooksPlan,
        @files : Array(FilePlan),
        @assets : AssetsPlan?,
        @accessories : Array(AccessoryPlan),
      )
      end

      def self.from(config : Config::DeployConfig) : Plan
        new(
          service: config.service,
          strategy: config.strategy_label,
          default_image: config.image,
          transfer_mode: config.transfer.try(&.mode),
          registry: config.registry,
          boot: config.boot,
          ssh: config.ssh,
          proxy: config.resolved_proxy,
          roles: build_roles(config),
          volumes: config.volumes,
          ports: config.ports,
          clear_env: config.env.try(&.clear) || {} of String => String,
          secrets: build_secrets(config),
          hooks: build_hooks(config),
          files: build_files(config),
          assets: build_assets(config),
          accessories: build_accessories(config),
        )
      end

      private def self.build_roles(config : Config::DeployConfig) : Array(RolePlan)
        config.servers.map do |role, server|
          RolePlan.new(
            name: role,
            hosts: server.hosts,
            image: server.image || config.image,
            managed: server.managed?,
            cmd: server.cmd,
            units: server.units,
            proxy: server.proxy,
            # Unmanaged units are operator-owned, so Meridian sets no stop timeout.
            stop_timeout: server.managed? ? server.effective_stop_timeout : nil,
          )
        end
      end

      private def self.build_secrets(config : Config::DeployConfig) : Array(String)
        names = (config.env.try(&.secret) || [] of String).dup
        names.uniq!
        names.sort!
        names
      end

      private def self.build_hooks(config : Config::DeployConfig) : HooksPlan
        hooks = config.hooks
        return HooksPlan.new(nil, nil, [] of {String, Array(Config::RemoteHookConfig)}) unless hooks

        remote_phases = [] of {String, Array(Config::RemoteHookConfig)}
        if remote = hooks.remote
          {
            "before_transfer" => remote.before_transfer,
            "after_transfer"  => remote.after_transfer,
            "after_upload"    => remote.after_upload,
            "before_start"    => remote.before_start,
            "after_start"     => remote.after_start,
            "before_switch"   => remote.before_switch,
            "after_switch"    => remote.after_switch,
            "after_deploy"    => remote.after_deploy,
          }.each do |phase, entries|
            next if entries.empty?
            remote_phases << {phase, entries}
          end
        end

        HooksPlan.new(
          pre_deploy: hooks.pre_deploy,
          post_deploy: hooks.post_deploy,
          remote: remote_phases,
        )
      end

      private def self.build_files(config : Config::DeployConfig) : Array(FilePlan)
        config.files.map do |entry|
          FilePlan.new(
            source: entry.source,
            destination: entry.destination,
            template: entry.template?,
            roles: entry.roles,
          )
        end
      end

      private def self.build_assets(config : Config::DeployConfig) : AssetsPlan?
        assets = config.assets
        return unless assets

        AssetsPlan.new(
          host: assets.host,
          command: assets.command,
          output_dir: assets.output_dir,
          retain_releases: assets.retain_releases,
          compression: assets.compression?,
        )
      end

      private def self.build_accessories(config : Config::DeployConfig) : Array(AccessoryPlan)
        accessories = config.accessories
        return [] of AccessoryPlan unless accessories

        accessories.map do |name, accessory|
          readiness = resolve_readiness(name, accessory)
          AccessoryPlan.new(
            name: name,
            image: accessory.image,
            host: accessory.host,
            port: accessory.port,
            network: accessory.network_name,
            volumes: accessory.volumes,
            cmd: accessory.cmd,
            clear_env_names: accessory.env.try(&.clear.keys) || [] of String,
            env_secrets: accessory.env.try(&.secret) || [] of String,
            secrets: accessory.secrets,
            depends_on: accessory.depends_on,
            readiness: readiness.as?(Config::AccessoryReadinessConfig),
            readiness_error: readiness.as?(String),
          )
        end
      end

      private def self.resolve_readiness(name : String, accessory : Config::AccessoryConfig) : Config::AccessoryReadinessConfig | String
        accessory.effective_ready(name)
      rescue ex : Config::ValidationError
        ex.message || "accessory '#{name}' readiness could not be resolved"
      end
    end
  end
end
