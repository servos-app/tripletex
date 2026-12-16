require_relative "test_helper"

class Tripletex::OAuthTest < Minitest::Test
  include TripletexTestHelpers

  TOKENS = {
    access_token: "access-1", token_type: "Bearer", expires_in: 3600, refresh_token: "refresh-1",
    company: {id: 4711, name: "Fjord AS", organizationNumber: "123456785"}
  }.freeze

  def test_builds_the_authorize_url_with_pkce_and_no_scope
    url = URI(oauth.authorize_url(redirect_uri: "https://servos.test/callback", state: "state-1",
      code_challenge: "challenge-1"))

    assert_equal "https://tripletex.no/v2/oauth/authorize", "#{url.scheme}://#{url.host}#{url.path}"
    assert_equal({"response_type" => "code", "client_id" => "client-1", "redirect_uri" => "https://servos.test/callback",
                  "state" => "state-1", "code_challenge" => "challenge-1", "code_challenge_method" => "S256"},
      URI.decode_www_form(url.query).to_h)
  end

  def test_authorizes_in_tripletexs_test_environment
    url = oauth(environment: :test).authorize_url(redirect_uri: "http://localhost/callback", state: "s",
      code_challenge: "c")

    assert url.start_with?("https://api-test.tripletex.tech/v2/oauth/authorize?")
  end

  def test_leaves_out_the_redirect_uri_so_tripletex_returns_to_the_registered_activation_url
    url = URI(oauth.authorize_url(state: "state-1", code_challenge: "challenge-1"))

    refute URI.decode_www_form(url.query).to_h.key?("redirect_uri")
  end

  def test_exchanges_a_code_without_a_redirect_uri
    respond_with_json(TOKENS)

    oauth.exchange(code: "code-1", code_verifier: "verifier-1")

    assert_token_request grant_type: "authorization_code", code: "code-1", code_verifier: "verifier-1"
  end

  def test_exchanges_the_code_with_its_verifier_for_the_companys_tokens
    respond_with_json(TOKENS)

    tokens = oauth.exchange(code: "code-1", code_verifier: "verifier-1", redirect_uri: "https://servos.test/callback")

    assert_equal "refresh-1", tokens.fetch("refresh_token")
    assert_equal 4711, tokens.dig("company", "id")
    assert_token_request grant_type: "authorization_code", code: "code-1", code_verifier: "verifier-1",
      redirect_uri: "https://servos.test/callback"
  end

  def test_refreshes_an_access_token
    respond_with_json(TOKENS)

    assert_equal "access-1", oauth.refresh("refresh-1").fetch("access_token")
    assert_token_request grant_type: "refresh_token", refresh_token: "refresh-1"
  end

  def test_a_refused_grant_is_an_authentication_error
    respond_with_json({error: "invalid_grant"}, status: 400)

    assert_raises(Tripletex::Errors::AuthenticationError) { oauth.refresh("removed") }
  end

  def test_a_refused_client_is_a_configuration_error
    respond_with_json({error: "invalid_client"}, status: 401)

    assert_raises(Tripletex::Errors::ConfigurationError) { oauth.refresh("refresh-1") }
  end

  def test_another_oauth_error_stays_an_api_error
    respond_with_json({error: "invalid_request"}, status: 400)

    assert_raises(Tripletex::Errors::BadRequestError) { oauth.refresh("refresh-1") }
  end

  def test_needs_a_client_id_and_a_client_secret
    assert_raises(Tripletex::Errors::ConfigurationError) { oauth(client_id: " ") }
    assert_raises(Tripletex::Errors::ConfigurationError) { oauth(client_secret: nil) }
  end

  def test_its_client_calls_with_a_bearer_access_token
    respond_with_json(TOKENS)
    respond_with_json({value: {id: 1}})

    assert_equal({"id" => 1}, oauth.client("refresh-1").customers.retrieve(1))
    assert_equal "Bearer access-1", last_request["Authorization"]
    assert_equal "/v2/customer/1", last_request.uri.path
  end

  def test_its_client_refreshes_again_and_retries_once_when_tripletex_rejects_the_access_token
    respond_with_json(TOKENS)
    respond_with_json({status: 401}, status: 401)
    respond_with_json(TOKENS.merge(access_token: "access-2"))
    respond_with_json({value: {id: 1}})

    assert_equal({"id" => 1}, oauth.client("refresh-1").customers.retrieve(1))
    assert_equal ["Bearer access-1", "Bearer access-2"], [requests[1], requests[3]].map { it["Authorization"] }
    assert_equal 4, requests.size
  end

  def test_its_client_reuses_the_access_token_across_calls
    respond_with_json(TOKENS)
    respond_with_json({value: {id: 1}})
    respond_with_json({value: {id: 2}})
    client = oauth.client("refresh-1")

    client.customers.retrieve(1)
    client.customers.retrieve(2)

    assert_equal 3, requests.size
  end

  def test_its_client_needs_a_refresh_token
    assert_raises(Tripletex::Errors::ConfigurationError) { oauth.client("") }
  end

  private

  def oauth(client_id: "client-1", client_secret: "secret-1", environment: :production)
    Tripletex::OAuth.new(client_id:, client_secret:, environment:, transport:)
  end

  def assert_token_request(**form)
    assert_tripletex_request last_request, "POST", "/oauth/token", auth: ["client-1", "secret-1"]
    assert_equal "application/x-www-form-urlencoded", last_request["Content-Type"]
    assert_equal form.to_h { |name, value| [name.to_s, value] }, URI.decode_www_form(last_request.body).to_h
  end
end
