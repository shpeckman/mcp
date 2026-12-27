require "./spec_helper"

private ACCEPT = HTTP::Headers{"X-Key" => "k", "Accept" => "a/b"}

private def get(url : String, method = "GET", body : String? = nil) : Guarded::HTTP::Response
  Guarded::HTTP.request(method, URI.parse(url), "Spec", headers: ACCEPT, body: body)
end

describe Guarded::URL do
  it "recognizes every spelling of this machine" do
    ["localhost", "LOCALHOST.", "a.localhost", "127.0.0.1", "127.9.9.9", "127.0.0.1.", "127.1", "2130706433", "0177.0.0.1",
     "0x7f000001", "0x7f.1", "0.0.0.0", "0", "::1", "[::1]", "::", "[::ffff:127.0.0.1]", "::ffff:7f00:1", "::ffff:0:0",
     "0:0:0:0:0:0:0:1", "::1%lo"].each { |host| {host, Guarded::URL.loopback?(host)}.should eq({host, true}) }
    ["example.com", "localhost.evil.com", "127.0.0.1.evil.com", "128.0.0.1", "10.0.0.1", "1.2.3.4.5", "", "abc", "::2", "::ffff:1.2.3.4",
     "2001:db8::1", "4294967296", "127.0.0.256"].each { |host| {host, Guarded::URL.loopback?(host)}.should eq({host, false}) }
  end

  it "judges templates by the host they name literally" do
    Guarded::URL.loopback_template?("http://localhost:{port}/x").should be_true
    Guarded::URL.loopback_template?("http://user@127.0.0.1/x").should be_true
    Guarded::URL.loopback_template?("http://[::1]:80/{x}").should be_true
    Guarded::URL.loopback_template?("http://{host}/x").should be_false
    Guarded::URL.loopback_template?("http://example.com/localhost").should be_false
  end

  it "treats default ports as the same origin" do
    Guarded::URL.same_origin?(URI.parse("https://a.com/x"), URI.parse("https://A.com:443/y")).should be_true
    Guarded::URL.same_origin?(URI.parse("https://a.com"), URI.parse("http://a.com")).should be_false
    Guarded::URL.same_origin?(URI.parse("https://a.com"), URI.parse("https://a.com:8443")).should be_false
  end

  it "stops placeholders from reaching this machine unnoticed" do
    uri = URI.parse("http://localhost/x")
    expect_raises(Guarded::SecurityError) { Guarded::URL.ensure_loopback_declared("http://{host}/x", uri, "Spec") }
    Guarded::URL.ensure_loopback_declared("http://localhost/{x}", uri, "Spec")
    Guarded::URL.loopback_url?("http://%6cocalhost:9200/t").should be_true
  end

  it "adds to queries and hides credentials" do
    uri = Guarded::URL.add_query(URI.parse("https://u:p@example.com/a?b=1"), URI::Params{"c" => "2"})
    uri.query.should eq("b=1&c=2")
    Guarded::URL.describe(uri).should eq("https://example.com/a")
    expect_raises(Guarded::ConfigurationError) { Guarded::URL.parse("http://a:b:c/?secret") }.message.not_nil!.should_not contain("secret")
  end
end

describe Guarded::HTTP do
  it "keeps credentials on redirects within an origin and drops them on others" do
    with_server(->(context : HTTP::Server::Context) { reply(context, "{}") }) do |other, other_seen|
      handler = ->(context : HTTP::Server::Context) do
        case context.request.path
        when "/same" then redirect(context, "/ok")
        when "/away" then redirect(context, "#{other}/ok")
        when "/post" then redirect(context, "#{other}/ok", 307)
        when "/303"  then redirect(context, "#{other}/ok", 303)
        when "/loop" then redirect(context, "/loop")
        else              reply(context, "{}")
        end
      end
      with_server(handler) do |url, seen|
        get("#{url}/same").uri.path.should eq("/ok")
        seen.last.headers["X-Key"].should eq("k")
        get("#{url}/away")
        other_seen.last.headers["X-Key"]?.should be_nil
        other_seen.last.headers["Accept"].should eq("a/b")

        expect_raises(Guarded::SecurityError, "body") { get("#{url}/post", "POST", "secret") }
        other_seen.size.should eq(1)
        get("#{url}/303", "POST", "secret")
        other_seen.last.method.should eq("GET")
        other_seen.last.body.should be_empty

        seen.clear
        expect_raises(Guarded::TransportError, "redirects") { get("#{url}/loop") }
        seen.size.should eq(Guarded::HTTP::MAX_REDIRECTS + 1)
      end
    end
  end

  it "refuses insecure URLs, also after a redirect" do
    expect_raises(Guarded::SecurityError, "HTTPS") { get("http://example.com/") }
    expect_raises(Guarded::SecurityError, "HTTPS") { get("http://localhost.evil.com/") }
    with_server(->(context : HTTP::Server::Context) { redirect(context, "http://169.254.169.254/latest") }) do |url, _|
      expect_raises(Guarded::SecurityError, "169.254") { get(url) }
    end
  end

  it "reports statuses and refuses headers that break out" do
    with_server(->(context : HTTP::Server::Context) { reply(context, "gone", status: 410) }) do |url, _|
      error = expect_raises(Guarded::HTTPError, "410") { get(url) }
      {error.status, error.body}.should eq({410, "gone"})
    end
    expect_raises(Guarded::SecurityError) { Guarded::HTTP.set_header(HTTP::Headers.new, "A", "b\r\nC: d") }
  end
end

describe Guarded::Environment do
  it "passes on harmless variables and those given" do
    ENV["MCP_SPEC_SECRET"] = "x"
    environment = Guarded::Environment.build({"A" => "1"})
    environment["A"].should eq("1")
    environment["PATH"]?.should eq(ENV["PATH"]?)
    environment.has_key?("MCP_SPEC_SECRET").should be_false
    Guarded::Environment.build(nil, ["MCP_SPEC_SECRET"]).should eq({"MCP_SPEC_SECRET" => "x"})
    expect_raises(Guarded::ConfigurationError) { Guarded::Environment.build({"A=B" => "1"}) }
  ensure
    ENV.delete("MCP_SPEC_SECRET")
  end
end
