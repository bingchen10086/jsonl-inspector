const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { performance } = require("node:perf_hooks");

const project = path.resolve(__dirname, "..");
const cli = path.join(project, "_build", "js", "release", "build", "cmd", "check", "check.js");
const probe = path.join(__dirname, "report-peak-memory.cjs");
const row = '{"level":"info","message":"processed batch","batch":24,"duration_ms":0.12}\n';
const broken = '{"level":"error","message":\n';
const batchSize = 4_096;
const batch = Buffer.from(row.repeat(batchSize));

function writeRows(fd, rowCount) {
  while (rowCount >= batchSize) {
    fs.writeFileSync(fd, batch);
    rowCount -= batchSize;
  }
  fs.writeFileSync(fd, row.repeat(rowCount));
}

function generateLog(file, rows) {
  const leadingRows = Math.floor(rows / 2);
  const fd = fs.openSync(file, "wx");
  try {
    writeRows(fd, leadingRows);
    fs.writeFileSync(fd, broken);
    writeRows(fd, rows - leadingRows - 1);
  } finally {
    fs.closeSync(fd);
  }
  return leadingRows;
}

function measure(file, rows) {
  const leadingRows = generateLog(file, rows);
  const started = performance.now();
  const result = spawnSync(process.execPath, ["--require", probe, cli, file], {
    cwd: project,
    encoding: "utf8",
    timeout: 60_000,
    windowsHide: true,
  });
  const durationMs = Math.round(performance.now() - started);
  if (result.error) throw result.error;
  assert.equal(result.status, 1, result.stderr);

  const reports = result.stdout.trim().split(/\r?\n/).map(JSON.parse);
  assert.equal(reports.length, 2);
  assert.equal(reports[0].line, leadingRows + 1);
  assert.equal(reports[0].byte_offset, leadingRows * Buffer.byteLength(row));
  assert.equal(reports[0].kind, "invalid_json");
  assert.deepEqual(reports[1], { type: "summary", valid: rows - 1, invalid: 1 });

  const { peak_rss_kib } = JSON.parse(result.stderr);
  assert.ok(Number.isFinite(peak_rss_kib) && peak_rss_kib > 0);
  return {
    rows,
    input_bytes: fs.statSync(file).size,
    invalid_line: reports[0].line,
    duration_ms: durationMs,
    peak_rss_kib,
  };
}

assert.ok(fs.existsSync(cli), "Run moon build --release cmd/check before benchmarking");
const directory = fs.mkdtempSync(path.join(os.tmpdir(), "jsonl-inspector-bench-"));
try {
  for (const rows of [100_000, 1_000_000]) {
    const file = path.join(directory, `log-${rows}.jsonl`);
    try {
      console.log(JSON.stringify(measure(file, rows)));
    } finally {
      if (fs.existsSync(file)) fs.unlinkSync(file);
    }
  }
} finally {
  fs.rmdirSync(directory);
}
