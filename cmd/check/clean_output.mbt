///|
#external
type CleanOutput

///|
extern "js" fn open_clean_output(filename : String) -> CleanOutput =
  #| (filename) => {
  #|   const fs = process.getBuiltinModule("node:fs");
  #|   const path = process.getBuiltinModule("node:path");
  #|   const target = path.resolve(filename);
  #|   let folder;
  #|   try {
  #|     if (fs.lstatSync(target, { throwIfNoEntry: false })) {
  #|       throw new Error("clean output already exists: " + filename);
  #|     }
  #|     folder = fs.mkdtempSync(path.join(path.dirname(target), ".jsonl-inspector-"));
  #|     const temporary = path.join(folder, "records.jsonl");
  #|     return { folder, temporary, target, fd: fs.openSync(temporary, "wx", 0o600) };
  #|   } catch (error) {
  #|     if (folder) {
  #|       try {
  #|         fs.rmdirSync(folder);
  #|       } catch (cleanupError) {
  #|         console.error("jsonl-inspector: temporary output cleanup failed: " + cleanupError.message);
  #|       }
  #|     }
  #|     console.error("jsonl-inspector: " + error.message);
  #|     return null;
  #|   }
  #| }

///|
extern "js" fn clean_output_is_open(output : CleanOutput) -> Bool =
  #| (output) => output !== null

///|
extern "js" fn clean_output_fd(output : CleanOutput) -> Int32 =
  #| (output) => output.fd

///|
fn write_clean_record(output : CleanOutput, bytes : Bytes) -> Bool {
  let fd = clean_output_fd(output)
  write_bytes(fd, bytes) && write_bytes(fd, b"\n")
}

///|
extern "js" fn publish_clean_output(output : CleanOutput) -> Bool =
  #| (output) => {
  #|   try {
  #|     const fs = process.getBuiltinModule("node:fs");
  #|     fs.fsyncSync(output.fd);
  #|     fs.closeSync(output.fd);
  #|     output.fd = -1;
  #|     fs.copyFileSync(output.temporary, output.target, fs.constants.COPYFILE_EXCL);
  #|     return true;
  #|   } catch (error) {
  #|     console.error("jsonl-inspector: could not publish clean output: " + error.message);
  #|     return false;
  #|   }
  #| }

///|
extern "js" fn discard_clean_output(output : CleanOutput) -> Unit =
  #| (output) => {
  #|   const fs = process.getBuiltinModule("node:fs");
  #|   const cleanup = (action) => {
  #|     try {
  #|       action();
  #|     } catch (error) {
  #|       console.error("jsonl-inspector: temporary output cleanup failed: " + error.message);
  #|     }
  #|   };
  #|   if (output.fd >= 0) cleanup(() => fs.closeSync(output.fd));
  #|   cleanup(() => fs.unlinkSync(output.temporary));
  #|   cleanup(() => fs.rmdirSync(output.folder));
  #| }
