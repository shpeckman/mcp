require "./spec_helper"

# Returns at most one byte per read, so that every line ending is split.
private class Trickle < IO
  def initialize(@io : IO::Memory)
  end

  def read(slice : Bytes) : Int32
    slice.empty? ? 0 : @io.read(slice[0, 1])
  end

  def write(slice : Bytes) : Nil
  end
end

private def events(text : String) : Array({String, String?, String?})
  results = [IO::Memory.new(text), Trickle.new(IO::Memory.new(text))].map do |io|
    stream = Guarded::EventStream.new(io)
    list = [] of {String, String?, String?}
    while event = stream.next?
      list << {event.type, event.data, event.id}
    end
    list
  end
  results[0].should eq(results[1])
  results[0]
end

describe Guarded::EventStream do
  it "reads events with any line ending" do
    ["\n", "\r", "\r\n"].each do |ending|
      text = ["\uFEFFevent: a", "data: 1", "data:2", ": note", "id: 7", "", "data", "", "ø: x", "data: ø", "", "data: cut"].join(ending)
      events(text).should eq([{"a", "1\n2", "7"}, {"message", "", nil}, {"message", "ø", nil}])
    end
  end

  it "ignores bad ids and retry times" do
    stream = Guarded::EventStream.new(IO::Memory.new("id: a\0b\nretry: 5x\n\nretry: 20\n\nid\ndata: x\n\n"))
    stream.next?.not_nil!.retry.should eq(20.milliseconds)
    stream.next?.not_nil!.id.should eq("")
    stream.next?.should be_nil
  end

  it "refuses endless events" do
    text = "data: #{"x" * (Guarded::EventStream::MAX_EVENT_SIZE + 1)}"
    expect_raises(Guarded::TransportError, "exceeds") { Guarded::EventStream.new(IO::Memory.new(text)).next? }
  end
end
