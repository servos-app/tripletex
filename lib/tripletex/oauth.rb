module Tripletex
  # A partner integration, published in Tripletex's marketplace, connects one company at a time with OAuth 2.0 and PKCE.
  # The authorization code is exchanged for an access token, which lasts an hour, and a refresh token, which lasts until
  # the customer removes the integration and doesn't change when it is used. Each token acts for its one company.
  #
  # @see https://developer.tripletex.no/docs/documentation/partner-integrations/
  class OAuth
    # Tripletex refuses a refresh token with `invalid_grant` once the customer removes the integration, and an
    # authorization code that expired, was used or doesn't match its verifier the same way.
    INVALID_GRANT = "invalid_grant"
    INVALID_CLIENT = "invalid_client"

    def initialize(client_id:, client_secret:, environment: :production, transport: Transport)
      if [client_id, client_secret].any? { |value| value.to_s.strip.empty? }
        raise Errors::ConfigurationError, "Tripletex OAuth needs a client id and a client secret"
      end

      @client_id = client_id
      @client_secret = client_secret
      @environment = environment
      @transport = transport
      @connection = Connection.new(Client.base_url(environment), transport:)
    end

    # Tripletex takes no scope: the integration's access is set in the partner portal. Without a `redirect_uri`,
    # Tripletex returns to the activation URL registered there; with one, it must be that URL exactly.
    def authorize_url(state:, code_challenge:, redirect_uri: nil)
      query = URI.encode_www_form({response_type: "code", client_id: @client_id, redirect_uri:, state:,
        code_challenge:, code_challenge_method: "S256"}.compact)
      "#{Client.base_url(@environment)}/oauth/authorize?#{query}"
    end

    # Returns the token response, whose `company` names the company the customer connected. `redirect_uri` is the one
    # the authorize URL sent, if any.
    def exchange(code:, code_verifier:, redirect_uri: nil)
      token(grant_type: "authorization_code", code:, code_verifier:, redirect_uri:)
    end

    def refresh(refresh_token) = token(grant_type: "refresh_token", refresh_token:)

    def client(refresh_token)
      Client.new(oauth: OAuthSession.new(self, refresh_token), environment: @environment, transport: @transport)
    end

    private

    def token(**form)
      @connection.request(:post, "/oauth/token", form:, basic_auth: [@client_id, @client_secret]).data
    rescue Errors::ApiError => error
      case error.details["error"]
      when INVALID_GRANT then raise Errors::AuthenticationError, error.response
      when INVALID_CLIENT then raise Errors::ConfigurationError, "Tripletex refused the OAuth client"
      else raise
      end
    end
  end
end
