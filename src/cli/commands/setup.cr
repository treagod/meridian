module Meridian
  module CLI
    module Commands
      class Setup < Command
        @file = Meridian::Paths::CONFIG_FILE
        @force = false

        def name : String
          "setup"
        end

        def summary : String
          "Install and start Caddy on web hosts"
        end

        def usage : String
          "Usage: meridian setup [options]"
        end

        def description : String
          "Install and start Caddy on web hosts.\n" \
          "Asks before restarting a Caddy that is already there."
        end

        def configure(parser : OptionParser) : Nil
          parser.on("--config PATH", "Path to deploy config (default: .meridian/deploy.yml)") { |v| @file = v }
          parser.on("--force", "Restart an existing shared Caddy without asking") { @force = true }
        end

        def rescuable : Array(Exception.class)
          super + [::Meridian::Proxy::SetupFailed.as(Exception.class)]
        end

        def failure_message : String
          "Proxy setup failed"
        end

        def call(ctx : Context, positionals : Array(String), remote_command : Array(String)) : Int32
          config = Config::Loader.load(@file)
          manager = ctx.proxy_manager_factory.call(config, ctx.ssh_executor, ctx.output)
          ::Meridian::Commands::Setup.new(
            config,
            manager,
            ssh_executor: ctx.ssh_executor,
            output: ctx.output,
            error: ctx.error,
            input: ctx.input
          ).run(force: @force) ? 0 : 1
        end
      end
    end
  end
end
