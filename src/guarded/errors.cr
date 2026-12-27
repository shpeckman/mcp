# Base class of the errors raised on purpose here and in the libraries built on this one.
class Guarded::Error < Exception
end

# Raised when a configuration is unusable.
class Guarded::ConfigurationError < Guarded::Error
end

# Raised when a request would cross a trust boundary, such as plain HTTP to a remote host.
class Guarded::SecurityError < Guarded::Error
end

# Raised when a server or program cannot be reached, or stops answering.
class Guarded::TransportError < Guarded::Error
end

# Raised when a server answers in a way its protocol does not allow.
class Guarded::InvalidResponse < Guarded::Error
end

# Raised when a server answers with a status of 400 or above.
class Guarded::HTTPError < Guarded::TransportError
  getter status : Int32

  # Returns the whole response body.
  getter body : String

  def initialize(request : String, @status : Int32, @body : String)
    super("#{request} returned #{@status}: #{@body.size > 500 ? "#{@body[0, 500]}…" : @body}")
  end
end
