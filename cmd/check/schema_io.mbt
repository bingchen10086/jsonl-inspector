///|
fn load_schema(path : String) -> @schema.Schema raise CommandError {
  let fd = open_input(path)
  guard fd >= 0 else { raise FileError }
  defer close_input(fd)
  let chunk = FixedArray::make(65_536, b'\x00')
  let bytes = @buffer.Buffer()
  while true {
    let count = read_chunk(fd, chunk)
    if count < 0 {
      raise FileError
    }
    if count == 0 {
      break
    }
    if bytes.length() + count > 1_048_576 {
      raise InvalidSchemaFile("schema file exceeds 1 MiB")
    }
    bytes.write_bytesview(chunk_view(chunk, count))
  }
  let ignore_bom = true
  let text = @utf8.decode(bytes.to_bytes(), ignore_bom~) catch {
    _ => raise InvalidSchemaFile("schema file is not valid UTF-8")
  }
  let reject_duplicate_keys = true
  let value = @json.parse(text, reject_duplicate_keys~) catch {
    error => raise InvalidSchemaFile(error.to_string())
  }
  @schema.Schema::compile(value) catch {
    error => raise InvalidSchemaFile(error.describe())
  }
}
