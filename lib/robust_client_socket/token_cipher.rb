# frozen_string_literal: true

require 'openssl'
require 'base64'

module RobustClientSocket
  # Seals "{client}_{timestamp}" to a service X25519 public key.
  # Wire format: Base64(ephemeral_public_der || iv || tag || ciphertext)
  # Key: HKDF-SHA256 over the X25519 shared secret, AES-256-GCM.
  module TokenCipher
    INFO = 'robust-socket-token-v1'
    KEY_LENGTH = 32
    IV_LENGTH = 12
    TAG_LENGTH = 16
    EPHEMERAL_DER_LENGTH = 44

    module_function

    def seal(plaintext, public_key_pem)
      recipient = read_public_key(public_key_pem)
      ephemeral = OpenSSL::PKey.generate_key('X25519')
      key = derive_key(ephemeral.derive(recipient))

      cipher = OpenSSL::Cipher.new('aes-256-gcm')
      cipher.encrypt
      cipher.key = key
      iv = cipher.random_iv
      cipher.auth_data = INFO

      ciphertext = cipher.update(plaintext) + cipher.final
      blob = ephemeral.public_to_der.b + iv + cipher.auth_tag + ciphertext

      ::Base64.strict_encode64(blob)
    rescue OpenSSL::PKey::PKeyError, OpenSSL::Cipher::CipherError => e
      raise SecurityError, "Encryption failed: #{e.message}"
    end

    def read_public_key(pem)
      key = OpenSSL::PKey.read(pem)
      raise SecurityError, 'Invalid public key' unless x25519_public?(key)

      key
    rescue OpenSSL::PKey::PKeyError => e
      raise SecurityError, "Invalid public key: #{e.message}"
    end

    def x25519_public?(key)
      key.oid == 'X25519' && !holds_private_key?(key)
    end

    def holds_private_key?(key)
      !key.raw_private_key.nil?
    rescue OpenSSL::PKey::PKeyError
      false
    end

    def derive_key(shared_secret)
      OpenSSL::KDF.hkdf(shared_secret, salt: '', info: INFO, length: KEY_LENGTH, hash: 'SHA256')
    end
  end
end
