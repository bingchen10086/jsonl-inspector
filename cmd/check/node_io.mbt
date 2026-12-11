///|
extern "js" fn arguments() -> FixedArray[String] =
  #| () => process.argv.slice(2)

///|
extern "js" fn set_exit_code(code : Int32) -> Unit =
  #| (code) => { process.exitCode = code; }

///|
extern "js" fn write_error(message : String) -> Unit =
  #| (message) => { console.error(message); }

///|
extern "js" fn open_input(path : String) -> Int32 =
  #| (path) => {
  #|   try {
  #|     return path === "-" ? 0 : process.getBuiltinModule("node:fs").openSync(path, "r");
  #|   } catch (error) {
  #|     console.error(`jsonl-inspector: ${error.message}`);
  #|     return -1;
  #|   }
  #| }

///|
extern "js" fn close_input(fd : Int32) -> Unit =
  #| (fd) => { process.getBuiltinModule("node:fs").closeSync(fd); }

///|
extern "js" fn read_chunk(fd : Int32, dst : FixedArray[Byte]) -> Int32 =
  #| (fd, dst) => {
  #|   try {
  #|     return process.getBuiltinModule("node:fs").readSync(fd, dst, 0, dst.length, null);
  #|   } catch (error) {
  #|     console.error(`jsonl-inspector: ${error.message}`);
  #|     return -1;
  #|   }
  #| }

///|
// The scanner consumes this view before the next read mutates the buffer.
extern "js" fn chunk_view(dst : FixedArray[Byte], count : Int32) -> Bytes =
  #| (dst, count) => dst.subarray(0, count)

///|
extern "js" fn encode_line(line : String) -> Bytes =
  #| (line) => Buffer.from(line + "\n", "utf8")

///|
extern "js" fn write_bytes(fd : Int32, bytes : Bytes) -> Bool =
  #| (fd, bytes) => {
  #|   try {
  #|     const fs = process.getBuiltinModule("node:fs");
  #|     let offset = 0;
  #|     while (offset < bytes.length) {
  #|       const written = fs.writeSync(fd, bytes, offset, bytes.length - offset);
  #|       if (written === 0) throw new Error("could not write output");
  #|       offset += written;
  #|     }
  #|     return true;
  #|   } catch (error) {
  #|     console.error(`jsonl-inspector: ${error.message}`);
  #|     return false;
  #|   }
  #| }

///|
fn write_line(line : String) -> Bool {
  write_bytes(1, encode_line(line))
}
