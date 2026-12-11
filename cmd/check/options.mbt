///|
let usage = "Usage: jsonl-inspector [--schema <schema.json>] [--clean <output.jsonl>] [--] <file|->"

///|
priv struct Options {
  input : String
  schema_path : String?
  clean_path : String?
}

///|
priv suberror CommandError {
  InvalidArguments(String)
  InvalidSchemaFile(String)
  FileError
}

///|
fn parse_options(args : ArrayView[String]) -> Options raise CommandError {
  let mut input = None
  let mut schema_path = None
  let mut clean_path = None
  let mut positional_only = false
  let mut index = 0
  while index < args.length() {
    let arg = args[index]
    index += 1
    if !positional_only && arg == "--" {
      positional_only = true
    } else if !positional_only && (arg == "--schema" || arg == "--clean") {
      guard args.get(index) is Some(path) &&
        path != "-" &&
        !path.has_prefix("--") else {
        raise InvalidArguments("\{arg} requires a file path")
      }
      if arg == "--schema" {
        guard schema_path is None else {
          raise InvalidArguments("--schema can only be specified once")
        }
        schema_path = Some(path)
      } else {
        guard clean_path is None else {
          raise InvalidArguments("--clean can only be specified once")
        }
        clean_path = Some(path)
      }
      index += 1
    } else if !positional_only && arg != "-" && arg.has_prefix("-") {
      raise InvalidArguments("unknown option \{arg}")
    } else {
      guard input is None else {
        raise InvalidArguments("expected exactly one input path")
      }
      input = Some(arg)
    }
  }
  guard input is Some(input) else {
    raise InvalidArguments("input path required")
  }
  { input, schema_path, clean_path, }
}
