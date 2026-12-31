# frozen_string_literal: true

# Unit tests with a fake transport and a local socket server. No calls to CPFHub, no credits.
require "minitest/autorun"
require "json"
require "socket"
require_relative "../lib/cpfhub"

class FakeTransport
  attr_reader :calls

  def initialize(*responses)
    @responses = responses
    @calls = []
  end

  def call(method, uri, headers, body, timeout)
    @calls << { method: method, uri: uri.to_s, headers: headers, body: body && JSON.parse(body), timeout: timeout }
    r = @responses.shift
    raise r if r.is_a?(Exception)

    [r.fetch(:status, 200), r.fetch(:headers, {}), r.key?(:body) ? JSON.generate(r[:body]) : ""]
  end
end

class CPFHubClientTest < Minitest::Test
  PERSON = { "cpf" => "12345678909", "name" => "Fulano de Tal", "nameUpper" => "FULANO DE TAL", "gender" => "M",
             "birthDate" => "15/06/1990", "day" => 15, "month" => 6, "year" => 1990 }.freeze

  def client(*responses, **opts)
    t = FakeTransport.new(*responses)
    [CPFHub.new(api_key: "test-key", transport: t, **opts), t]
  end

  def ok(data, status = 200)
    { status: status, body: { "success" => true, "data" => data } }
  end

  def test_redirect_is_an_error
    c, = client({ status: 302, headers: { "Location" => "https://example.com" } })
    assert_equal 302, assert_raises(CPFHub::Error) { c.lookup("12345678909") }.status
  end

  def test_inspect_hides_api_key
    refute_includes CPFHub.new(api_key: "secret-key").inspect, "secret-key"
  end

  def test_requires_api_key
    assert_raises(ArgumentError) { CPFHub.new(api_key: "") }
  end

  def test_lookup
    c, t = client(ok(PERSON))
    p = c.lookup("123.456.789-09")
    call = t.calls.first
    assert_equal :get, call[:method]
    assert_equal "https://api.cpfhub.io/cpf/12345678909", call[:uri]
    assert_equal "test-key", call[:headers]["x-api-key"]
    refute call[:headers].key?("Authorization")
    assert_equal "cpfhub-ruby/#{CPFHub::VERSION}", call[:headers]["User-Agent"]
    assert_equal 30, call[:timeout]
    assert_equal "Fulano de Tal", p.name
    assert_equal "15/06/1990", p.birth_date
    assert_equal "15/06/1990", p["birthDate"]
  end

  def test_lookup_invalid_cpf_no_request
    c, t = client
    assert_raises(ArgumentError) { c.lookup("123") }
    assert_empty t.calls
  end

  def test_error_mapping
    [
      [400, { "success" => false, "data" => nil, "error" => { "message" => "CPF inválido. Deve conter 11 dígitos." } }, CPFHub::BadRequestError, "CPF inválido. Deve conter 11 dígitos."],
      [401, { "success" => false, "error" => "API Key inválida" }, CPFHub::AuthenticationError, "API Key inválida"],
      [403, { "success" => false, "error" => "Limite de créditos excedido" }, CPFHub::ForbiddenError, "Limite de créditos excedido"],
      [404, { "success" => false, "data" => nil, "error" => { "message" => "CPF não encontrado na base de dados" } }, CPFHub::NotFoundError, "CPF não encontrado na base de dados"],
      [422, { "success" => false, "data" => nil, "error" => { "message" => "Dígito verificador incorreto." } }, CPFHub::UnprocessableEntityError, "Dígito verificador incorreto."],
      [503, { "success" => false, "error" => "usage_unavailable", "message" => "Tente novamente." }, CPFHub::ServerError, "Tente novamente."]
    ].each do |status, body, klass, message|
      c, = client({ status: status, body: body })
      err = assert_raises(klass) { c.lookup("12345678909") }
      assert_kind_of CPFHub::Error, err
      assert_equal status, err.status
      assert_equal message, err.message
    end
  end

  def test_rate_limit_retry_after_no_retry
    c, t = client({ status: 429, headers: { "retry-after" => ["12"] }, body: { "success" => false, "error" => { "message" => "Limite" } } }, ok(PERSON))
    err = assert_raises(CPFHub::RateLimitError) { c.lookup("12345678909") }
    assert_equal 12, err.retry_after
    assert_equal 1, t.calls.size
  end

  def test_lookup_realtime
    data = { "cpf" => "12345678909", "name" => "FULANO DE TAL", "birthDate" => "15/06/1990", "deathYear" => nil,
             "situation" => "REGULAR", "controlCode" => "A1B2.C3D4.E5F6.7890" }
    c, t = client(ok(data))
    r = c.lookup_realtime("123.456.789-09", "15061990")
    call = t.calls.first
    assert_equal :post, call[:method]
    assert_equal "https://api.cpfhub.io/cpf/realtime", call[:uri]
    assert_equal({ "cpf" => "12345678909", "birthDate" => "15/06/1990" }, call[:body])
    assert_equal "application/json", call[:headers]["Content-Type"]
    assert_operator call[:timeout], :>=, 60
    assert_equal "REGULAR", r.situation
    assert r.regular?
    assert_nil r.death_year
    assert_nil r.validation_url
    assert_equal "A1B2.C3D4.E5F6.7890", r.control_code
  end

  def test_lookup_realtime_date_and_death_year
    require "date"
    c, t = client(ok({ "situation" => "TITULAR FALECIDO", "deathYear" => 2020 }))
    r = c.lookup_realtime("12345678909", Date.new(1950, 1, 2))
    assert_equal "02/01/1950", t.calls.first[:body]["birthDate"]
    assert_equal 2020, r.death_year
  end

  def test_lookup_realtime_invalid_birth_date_no_request
    c, t = client
    assert_raises(ArgumentError) { c.lookup_realtime("12345678909", "1990/06/15") }
    assert_empty t.calls
  end

  def test_realtime_errors_not_retried
    [[422, CPFHub::UnprocessableEntityError], [502, CPFHub::ServerError], [503, CPFHub::ServerError]].each do |status, klass|
      c, t = client({ status: status, body: { "success" => false, "data" => nil, "error" => { "message" => "x" } } }, ok({}))
      assert_raises(klass) { c.lookup_realtime("12345678909", "15/06/1990") }
      assert_equal 1, t.calls.size
    end
  end

  def test_realtime_timeout_not_retried
    c, t = client(Net::ReadTimeout.new, ok({}))
    err = assert_raises(CPFHub::TimeoutError) { c.lookup_realtime("12345678909", "15/06/1990") }
    assert_match(/do not retry/, err.message)
    assert_equal 1, t.calls.size
  end

  def test_connection_error
    c, = client(Errno::ECONNREFUSED.new)
    assert_raises(CPFHub::ConnectionError) { c.lookup("12345678909") }
  end

  def test_quota
    c, t = client(ok({ "plan" => "Básico", "remainingCredits" => 750, "usedCredits" => 250.5, "billingStatus" => "active" }))
    q = c.quota
    assert_equal "https://api.cpfhub.io/quota", t.calls.first[:uri]
    assert_equal 750, q.remaining_credits
    assert_in_delta 250.5, q.used_credits
  end

  def test_bulk
    job = { "jobId" => "job-1", "status" => "processing", "totalRecords" => 2, "invalid" => 0 }
    done = { "id" => "job-1", "status" => "done", "found" => 1, "not_found" => 1, "cpfs" => [{ "cpf" => "11144477735", "found" => true, "name" => "Ana" }] }
    c, t = client(ok(job, 202), ok({ "id" => "job-1", "status" => "processing", "cpfs" => [] }), ok(done))
    j = c.bulk_submit(["111.444.777-35", "52998224725"], file_name: "x.csv")
    assert_equal "job-1", j.job_id
    assert_equal({ "cpfs" => ["111.444.777-35", "52998224725"], "fileName" => "x.csv" }, t.calls.first[:body])
    s = c.bulk_wait("job-1", interval: 0.001)
    assert_equal "done", s.status
    assert_equal "Ana", s.cpfs.first["name"]
    assert_equal "https://api.cpfhub.io/cpf/bulk/job-1", t.calls.last[:uri]
  end

  def test_bulk_limits
    c, t = client
    assert_raises(ArgumentError) { c.bulk_submit([]) }
    assert_raises(ArgumentError) { c.bulk_submit(["12345678909"] * 10_001) }
    assert_empty t.calls
  end

  def test_valid_cpf
    assert CPFHub::Client.valid_cpf?("529.982.247-25")
    refute CPFHub::Client.valid_cpf?("11111111111")
    refute CPFHub::Client.valid_cpf?("52998224724")
  end

  # Exercises the real Net::HTTP transport against a local socket server.
  def test_net_http_transport_against_local_server
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    received = nil
    thread = Thread.new do
      sock = server.accept
      request = +""
      request << sock.readpartial(4096) until request.include?("\r\n\r\n")
      received = request
      body = JSON.generate("success" => true, "data" => PERSON)
      sock.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
      sock.close
    end
    c = CPFHub.new(api_key: "local-key", base_url: "http://127.0.0.1:#{port}")
    assert_equal "Fulano de Tal", c.lookup("12345678909").name
    thread.join
    assert_match(%r{\AGET /cpf/12345678909 HTTP/1.1}, received)
    assert_match(/x-api-key: local-key/i, received)
  ensure
    server&.close
  end
end
