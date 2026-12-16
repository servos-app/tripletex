module Tripletex
  # Authenticates calls with an access token minted from a partner integration's refresh token.
  class OAuthSession
    def initialize(oauth, refresh_token)
      raise Errors::ConfigurationError, "Tripletex OAuth needs a refresh token" if refresh_token.to_s.strip.empty?

      @oauth = oauth
      @refresh_token = refresh_token
    end

    # An access token can expire mid-run, so a rejected one is replaced and the call tried once more. Refreshing
    # happens outside the rescue: a refused refresh token means the customer removed the integration.
    def authenticate
      current_token = token
      begin
        yield current_token
      rescue Errors::AuthenticationError
        @token = nil
        yield token
      end
    end

    private

    def token = @token ||= @oauth.refresh(@refresh_token).fetch("access_token")
  end
end
