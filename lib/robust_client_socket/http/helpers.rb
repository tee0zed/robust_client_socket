module RobustClientSocket
  module HTTP
    module Helpers
      def self.included(base)
        base.extend(PrivateClassMethods)
        base.private_class_method(*PrivateClassMethods.instance_methods(false))
      end
    end

    module PrivateClassMethods
      def robust_headers
        {
          'Content-Type' => 'application/json',
          'Accept' => 'application/json',
          'User-Agent' => "RobustClientSocket/#{RobustClientSocket::VERSION}"
        }
      end

      def secure_token
        encrypted_data(app_token)
      end

      def encrypted_data(data)
        TokenCipher.seal(data, public_key)
      end

      def public_key
        credentials[:public_key]
      end

      def app_token
        "#{client_name}_#{time_now_in_utc}"
      end

      def time_now_in_utc
        Process.clock_gettime(Process::CLOCK_REALTIME, :millisecond)
      end
    end
  end
end
