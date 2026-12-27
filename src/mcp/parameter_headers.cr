# :nodoc:
#
# Mirrors arguments into HTTP headers where the input schema asks for it with `x-mcp-header`.
module MCP::ParameterHeaders
  private KEYWORD = "x-mcp-header"
  private TOKEN   = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/
  private PLAIN   = /\A(?:[\x21-\x7E](?:[\x20-\x7E\t]*[\x21-\x7E])?)?\z/

  # Keywords whose value maps names to schemas, and those whose value is data.
  private MAPS = {"$defs", "definitions", "properties", "patternProperties", "dependentSchemas"}
  private DATA = {"enum", "const", "default", "examples", "required"}

  class InvalidAnnotation < Guarded::Error
  end

  private record Field, path : Array(String), name : String

  # Returns why the annotations in *schema* are invalid, or `nil`.
  def self.problem(schema : JSON::Any) : String?
    fields(schema)
    nil
  rescue ex : InvalidAnnotation
    ex.message
  end

  # Raises `InvalidAnnotation` when the annotations are invalid.
  def self.build(schema : JSON::Any, arguments : Hash(String, JSON::Any)) : ::HTTP::Headers
    headers = ::HTTP::Headers.new
    fields(schema).each do |field|
      value = field.path.reduce(JSON::Any.new(arguments)) { |any, key| any.as_h?.try(&.[key]?) || JSON::Any.new(nil) }
      case raw = value.raw
      when String, Bool, Int64, Float64 then headers["Mcp-Param-#{field.name}"] = encode(raw.to_s)
      end
    end
    headers
  end

  # Returns *value* as is if a header can hold it, else in Base64 with a marker.
  def self.encode(value : String) : String
    marked = value.starts_with?("=?base64?") && value.ends_with?("?=")
    return value if !marked && value.matches?(PLAIN)
    "=?base64?#{Base64.strict_encode(value)}?="
  end

  private def self.fields(schema : JSON::Any) : Array(Field)
    result = [] of Field
    collect(schema, [] of String, result)
    if result.map(&.name.downcase).uniq!.size < result.size
      raise InvalidAnnotation.new("#{KEYWORD} names are not unique")
    end
    result
  end

  # *path* is `nil` below anything but `properties`, where no annotation may appear.
  private def self.collect(schema : JSON::Any, path : Array(String)?, result : Array(Field)) : Nil
    hash = schema.as_h? || return
    if header = hash[KEYWORD]?
      name = header.as_s?
      raise InvalidAnnotation.new("#{KEYWORD} is not a header name") unless name && name.matches?(TOKEN)
      raise InvalidAnnotation.new("#{KEYWORD} #{name} is not on a plain property") if path.nil? || path.empty?
      unless hash["type"]?.try(&.as_s?).in?("string", "integer", "boolean")
        raise InvalidAnnotation.new("#{KEYWORD} #{name} is on a property that is no string, integer or boolean")
      end
      result << Field.new(path, name)
    end
    hash.each do |keyword, value|
      if keyword == "properties" && path && (properties = value.as_h?)
        properties.each { |name, inner| collect(inner, path + [name], result) }
      elsif MAPS.includes?(keyword)
        value.as_h?.try &.each_value { |inner| collect(inner, nil, result) }
      elsif !DATA.includes?(keyword)
        (value.as_a? || [value]).each { |inner| collect(inner, nil, result) }
      end
    end
  end
end
