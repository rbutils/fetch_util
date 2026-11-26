# frozen_string_literal: true

module FetchUtil
  class Extractor
    class OwnedEvaluation
      def initialize(page, script, budget:)
        @page = page
        @script = script
        @budget = budget
        @group = "fetch-util-owned-#{object_id}"
      end

      def call
        @completed = false
        @collect_after_finish = false
        @deadline = monotonic_time + @budget
        response = command(
          "Runtime.callFunctionOn",
          functionDeclaration: "function() { return #{@script}; }",
          executionContextId: @page.main_frame.execution_id!,
          objectGroup: @group,
          returnByValue: false
        ).fetch("result")
        @object_id = response["objectId"]
        return response["value"] unless @object_id

        properties = command("Runtime.getProperties", objectId: @object_id, ownProperties: true).fetch("result")
        values = properties.to_h { |property| [property.fetch("name"), property["value"]] }
        unless values.dig("owned", "type") == "boolean" && values.dig("finish", "type") == "function" &&
               (!values.key?("prepare") || values.dig("prepare", "type") == "function") &&
               (!values.key?("collectAfterFinish") || values.dig("collectAfterFinish", "type") == "boolean")
          raise ExtractionError, "Invalid owned extraction work descriptor"
        end
        @collect_after_finish = values.dig("collectAfterFinish", "value") == true

        if values.dig("owned", "value") == true
          if values.key?("prepare")
            collect_completed_work
            command(
              "Runtime.callFunctionOn",
              objectId: @object_id,
              functionDeclaration: "function() { return this.prepare(); }",
              returnByValue: false
            )
          end
          collect_completed_work
        end
        result = command(
          "Runtime.callFunctionOn",
          objectId: @object_id,
          functionDeclaration: "function() { return this.finish(); }",
          returnByValue: true
        ).fetch("result")["value"]
        @completed = true
        result
      ensure
        release_work
        collect_released_work
      end

      private

      def monotonic_time
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def command(method, **parameters)
        remaining = @deadline - monotonic_time
        raise Ferrum::TimeoutError, "Owned extraction deadline exceeded" unless remaining.positive?

        @page.timeout = remaining if @page.respond_to?(:timeout=)
        response = @page.command(method, **parameters)
        details = response["exceptionDetails"]
        result = response["result"]
        if details || result.is_a?(Hash) && result["subtype"] == "error"
          error = details && details["exception"]
          error ||= result if result.is_a?(Hash)
          error ||= { "className" => "Error", "description" => details && details["text"] }
          if Ferrum::JavaScriptError.instance_method(:initialize).arity == 1
            raise Ferrum::JavaScriptError, (details || {}).merge("exception" => error)
          end

          raise Ferrum::JavaScriptError.new(error, details && details["stackTrace"])
        end

        response
      end

      def collect_completed_work
        command("HeapProfiler.collectGarbage")
      rescue Ferrum::BrowserError
        # Older injected transports can lack this optional browser command.
        # The complete owned work still runs; no extraction is retried.
        nil
      end

      def collect_released_work
        return unless @completed && @collect_after_finish
        return unless monotonic_time < @deadline

        collect_completed_work
      rescue Ferrum::Error
        # Retirement is optional after a complete result has been serialized.
        # Keep that result and never retry extraction or extend its deadline.
        nil
      end

      def release_work
        if @object_id
          @page.command(
            "Runtime.callFunctionOn",
            objectId: @object_id,
            functionDeclaration: "function() { if (typeof this.dispose === 'function') this.dispose(); }",
            returnByValue: true,
            async: true
          )
        end
      rescue Ferrum::Error
        nil
      ensure
        begin
          @page.command("Runtime.releaseObjectGroup", objectGroup: @group, async: true)
        rescue Ferrum::Error
          nil
        end
      end
    end
  end
end
