# frozen_string_literal: true

require 'openssl'
require 'base64'

module RobustClientSocket
  # A named asymmetric token scheme. Built-ins are X25519 and X448.
  # Register your own with CipherRegistry.register(:name, scheme).
  # A scheme answers seal(plaintext, public_key_pem) and read_public_key(pem).
  module CipherRegistry
    UnknownCipher = Class.new(SecurityError)

    @schemes = {}

    class << self
      def register(name, scheme)
        raise ArgumentError, 'cipher name must be a Symbol' unless name.is_a?(Symbol)
        raise ArgumentError, 'cipher must answer seal and read_public_key' unless scheme.respond_to?(:seal) && scheme.respond_to?(:read_public_key)

        @schemes[name] = scheme
        name
      end

      def fetch(name)
        @schemes.fetch(name.to_sym) { raise UnknownCipher, "Unknown cipher: #{name}" }
      end

      def registered?(name)
        @schemes.key?(name.to_sym)
      end
    end
  end

  module EcdhCipher
    IV_LENGTH = 12
    TAG_LENGTH = 16
    KEY_LENGTH = 32

    def self.build(algorithm, ephemeral_der_length)
      Module.new do
        extend self

        const_set(:ALGORITHM, algorithm)
        const_set(:EPHEMERAL_DER_LENGTH, ephemeral_der_length)
        const_set(:INFO, "robust-socket-token-v1-#{algorithm.downcase}")

        def seal(plaintext, public_key_pem)
          recipient = read_public_key(public_key_pem)
          ephemeral = OpenSSL::PKey.generate_key(self::ALGORITHM)
          blob = ephemeral.public_to_der.b + gcm_seal(derive_key(ephemeral.derive(recipient)), plaintext)

          ::Base64.strict_encode64(blob)
        rescue OpenSSL::PKey::PKeyError, OpenSSL::Cipher::CipherError => e
          raise SecurityError, "Encryption failed: #{e.message}"
        end

        def read_public_key(pem)
          key = OpenSSL::PKey.read(pem)
          raise SecurityError, 'Invalid public key' unless public_key?(key)

          key
        rescue OpenSSL::PKey::PKeyError => e
          raise SecurityError, "Invalid public key: #{e.message}"
        end

        def public_key?(key)
          key.oid == self::ALGORITHM && !holds_private_key?(key)
        end

        def holds_private_key?(key)
          !key.raw_private_key.nil?
        rescue OpenSSL::PKey::PKeyError
          false
        end

        def derive_key(shared_secret)
          OpenSSL::KDF.hkdf(shared_secret, salt: '', info: self::INFO, length: EcdhCipher::KEY_LENGTH, hash: 'SHA256')
        end

        def gcm_seal(key, plaintext)
          cipher = OpenSSL::Cipher.new('aes-256-gcm')
          cipher.encrypt
          cipher.key = key
          iv = cipher.random_iv
          cipher.auth_data = self::INFO
          ciphertext = cipher.update(plaintext) + cipher.final

          iv + cipher.auth_tag + ciphertext
        end
      end
    end
  end

  X25519 = EcdhCipher.build('X25519', 44)
  X448 = EcdhCipher.build('X448', 68)

  CipherRegistry.register(:x25519, X25519)
  CipherRegistry.register(:x448, X448)

  # Default cipher. TokenCipher.seal keeps the previous call shape.
  module TokenCipher
    module_function

    def seal(plaintext, public_key_pem, cipher: :x25519)
      CipherRegistry.fetch(cipher).seal(plaintext, public_key_pem)
    end

    def read_public_key(pem, cipher: :x25519)
      CipherRegistry.fetch(cipher).read_public_key(pem)
    end
  end
end
