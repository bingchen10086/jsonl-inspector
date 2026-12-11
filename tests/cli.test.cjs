const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { test } = require("node:test");

const project = path.resolve(__dirname, "..");
const executable = path.join(project, "_build", "js", "debug", "build", "cmd", "check", "check.js");
const peopleSchema = path.join(project, "examples", "people.schema.json");

function temporaryDirectory(t) {
  const parent = fs.realpathSync(os.tmpdir());
  const prefix = "jsonl-inspector-test-";
  const directory = fs.mkdtempSync(path.join(parent, prefix));
  t.after(() => {
    const actual = fs.realpathSync(directory);
    assert.equal(path.dirname(actual), parent);
    assert.ok(path.basename(actual).startsWith(prefix));
    fs.rmSync(actual, { recursive: true });
  });
  return directory;
}

function run(args, input, nodeOptions = []) {
  const result = spawnSync(process.execPath, [...nodeOptions, executable, ...args], {
    cwd: project,
    encoding: "utf8",
    input,
    timeout: 20_000,
    windowsHide: true,
  });
  if (result.error) throw result.error;
  assert.equal(result.signal, null, result.stderr);
  return {
    status: result.status,
    stderr: result.stderr,
    reports: result.stdout.split(/\r?\n/).filter(Boolean).map(JSON.parse),
  };
}

function summary(valid, invalid) {
  return { type: "summary", valid, invalid };
}

test("data import exports only validated records and retains their original bytes", (t) => {
  const directory = temporaryDirectory(t);
  const source = path.join(directory, "来源.jsonl");
  const clean = path.join(directory, "合格.jsonl");
  const first = ' {"id":1.00,"name":"林"} ';
  const second = '{"id":"2"}';
  const fourth = '{"id":9007199254740993,"name":"周"}';
  fs.writeFileSync(source, first + "\r\n" + second + "\r\n" + '{"id":3,' + "\r\n" + fourth);

  const { status, reports, stderr } = run(["--schema", peopleSchema, "--clean", clean, source]);
  assert.equal(status, 1);
  assert.equal(stderr, "");
  assert.deepEqual(reports[0], {
    type: "finding",
    line: 2,
    byte_offset: Buffer.byteLength(first + "\r\n"),
    kind: "schema_violation",
    violations: [
      { kind: "missing_required", path: "/name" },
      { kind: "type_mismatch", path: "/id", expected: "integer", actual: "string" },
    ],
    violations_truncated: false,
  });
  assert.equal(reports[1].line, 3);
  assert.equal(reports[1].byte_offset, Buffer.byteLength(first + "\r\n" + second + "\r\n"));
  assert.equal(reports[1].kind, "invalid_json");
  assert.equal(reports[1].detail, "Unexpected end of file");
  assert.deepEqual(reports[2], summary(2, 2));
  assert.equal(fs.readFileSync(clean, "utf8"), first + "\n" + fourth + "\n");
  assert.deepEqual(fs.readdirSync(directory).sort(), [path.basename(source), path.basename(clean)].sort());
});

test("CI observes pass, invalid data, and invalid configuration as distinct statuses", (t) => {
  const directory = temporaryDirectory(t);
  const schema = path.join(directory, "schema.json");
  const clean = path.join(directory, "clean.jsonl");
  fs.writeFileSync(schema, '{"type":"string","type":"number"}');

  assert.deepEqual(run(["--schema", peopleSchema, "-"], '{"id":1e2,"name":"valid"}'), {
    status: 0,
    stderr: "",
    reports: [summary(1, 0)],
  });

  const invalid = run(["--schema", peopleSchema, "-"], '{"id":9007199254740993.5,"name":"invalid"}');
  assert.equal(invalid.status, 1);
  assert.deepEqual(invalid.reports[0].violations, [
    { kind: "type_mismatch", path: "/id", expected: "integer", actual: "number" },
  ]);
  assert.deepEqual(invalid.reports[1], summary(0, 1));

  const badSchema = run(["--schema", schema, "--clean", clean, "-"], '"never scanned"');
  assert.equal(badSchema.status, 2);
  assert.match(badSchema.stderr, /invalid schema.+[Dd]uplicate key/);
  assert.deepEqual(badSchema.reports, []);
  assert.equal(fs.existsSync(clean), false);
});

test("log inspection recovers after invalid encoding and oversized rows across read boundaries", () => {
  const first = Buffer.from(" ".repeat(65_534) + '"字"\r\n');
  const corrupt = Buffer.from([0xff, 0x0a]);
  const long = Buffer.from(" ".repeat(1_048_577) + "\n");
  assert.deepEqual(run(["-"], Buffer.concat([first, corrupt, long, Buffer.from("true")])), {
    status: 1,
    stderr: "",
    reports: [
      { type: "finding", line: 2, byte_offset: first.length, kind: "invalid_utf8" },
      { type: "finding", line: 3, byte_offset: first.length + corrupt.length, kind: "line_too_long" },
      summary(2, 2),
    ],
  });
});

test("array diagnostics retain the first 64 positions and flag truncation", (t) => {
  const directory = temporaryDirectory(t);
  const schema = path.join(directory, "array.json");
  fs.writeFileSync(schema, '{"type":"array","items":{"type":"string"}}');
  const result = run(["--schema", schema, "-"], JSON.stringify(Array(100).fill(null)));
  assert.equal(result.status, 1);
  assert.equal(result.reports[0].violations.length, 64);
  assert.equal(result.reports[0].violations[63].path, "/63");
  assert.equal(result.reports[0].violations_truncated, true);
  assert.deepEqual(result.reports[1], summary(0, 1));
});

test("existing paths are never replaced by clean output", (t) => {
  const directory = temporaryDirectory(t);
  const source = path.join(directory, "source.jsonl");
  fs.writeFileSync(source, "true\n");
  const result = run(["--clean", source, source]);
  assert.equal(result.status, 2);
  assert.match(result.stderr, /clean output already exists/);
  assert.equal(fs.readFileSync(source, "utf8"), "true\n");
  assert.deepEqual(fs.readdirSync(directory), [path.basename(source)]);
});

test("a read failure after writing accepted data removes temporary output", (t) => {
  const directory = temporaryDirectory(t);
  const clean = path.join(directory, "clean.jsonl");
  const fault = path.join(directory, "read-fault.cjs");
  fs.writeFileSync(fault, [
    'const fs = require("node:fs");',
    "const read = fs.readSync;",
    "let inputReads = 0;",
    "fs.readSync = (fd, ...args) => {",
    '  if (fd === 0 && ++inputReads === 2) throw new Error("simulated read failure");',
    "  return read(fd, ...args);",
    "};",
  ].join("\n"));
  const result = run(["--clean", clean, "-"], "true\n", ["--require", fault]);
  assert.equal(result.status, 2);
  assert.match(result.stderr, /simulated read failure/);
  assert.deepEqual(result.reports, []);
  assert.deepEqual(fs.readdirSync(directory), [path.basename(fault)]);
});

test("export does not replace a destination created during the scan", (t) => {
  const directory = temporaryDirectory(t);
  const clean = path.join(directory, "clean.jsonl");
  const race = path.join(directory, "competing-output.cjs");
  fs.writeFileSync(race, [
    'const fs = require("node:fs");',
    "const copy = fs.copyFileSync;",
    "fs.copyFileSync = (source, target, mode) => {",
    '  fs.writeFileSync(target, "another result\\n", { flag: "wx" });',
    "  return copy(source, target, mode);",
    "};",
  ].join("\n"));
  const result = run(["--clean", clean, "-"], "true\n", ["--require", race]);
  assert.equal(result.status, 2);
  assert.match(result.stderr, /could not publish clean output/);
  assert.deepEqual(result.reports, []);
  assert.equal(fs.readFileSync(clean, "utf8"), "another result\n");
  assert.deepEqual(fs.readdirSync(directory).sort(), [path.basename(race), path.basename(clean)].sort());
});
