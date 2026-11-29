# frozen_string_literal: true

require 'openssl'
require 'base64'

module RobustClientSocket
  class Cipher
    UnknownCipher = Class.new(SecurityError)
    KEY_LENGTH = 32
    CIPHERS = []

    class << self
      def ciphers
        CIPHERS
      end

      def register_cipher(name)
        raise ArgumentError, 'cipher name must be a Symbol' unless name.is_a?(Symbol)

        CIPHERS.delete(self)
        @cipher_name = name
        CIPHERS << self
        name
      end

      def cipher_name
        @cipher_name
      end

      def fetch(name)
        found = ciphers.find { |cipher| cipher.cipher_name == name.to_sym }
        return found if found

        raise UnknownCipher, "Unknown cipher: #{name}"
      end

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

      private

      def public_key?(key)
        key.oid == self::ALGORITHM && !holds_private_key?(key)
      end

      def holds_private_key?(key)
        !key.raw_private_key.nil?
      rescue OpenSSL::PKey::PKeyError
        false
      end

      def derive_key(shared_secret)
        OpenSSL::KDF.hkdf(shared_secret, salt: '', info: self::INFO, length: KEY_LENGTH, hash: 'SHA256')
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
