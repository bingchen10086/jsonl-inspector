# JSONL 巡检器

逐行检查 JSON Lines 文件。CLI 会在标准输出报告坏行和扫描汇总，继续检查后续记录。MoonBit 库也可接收来自其他数据源的字节块。

## 运行

安装 [MoonBit 工具链](https://www.moonbitlang.com/download) 和 [Node.js](https://nodejs.org/) 22.3 或更新版本，然后获取源码并运行示例：

```sh
git clone https://github.com/bingchen10086/jsonl-inspector.git
cd jsonl-inspector
moon run cmd/check -- examples/mixed.jsonl
```

示例故意保留了一条坏数据。使用 LF 换行时，预期退出码为 `1`，输出如下：

```jsonl
{"type":"finding","line":2,"byte_offset":22,"kind":"invalid_json","detail":"Unexpected end of file"}
{"type":"summary","valid":2,"invalid":1}
```

示例包含两条有效记录和一条损坏记录。也可传入 `-` 从标准输入读取。每个坏行对应一条 JSON 报告，`line` 从 1 起算，`byte_offset` 是从 0 起算的行首字节位置。JSON 语法错误的 `detail` 会给出解析失败的原因，其中的行列按该条记录本身计算。扫描完成后输出 `summary`，给出有效行和无效行总数。

退出码 `0` 表示全部有效，`1` 表示发现坏行，`2` 表示参数或 I/O 错误。

## 校验字段

```sh
moon run cmd/check -- --schema examples/people.schema.json examples/people.jsonl
```

字段校验失败的记录报告为 `schema_violation`。`violations` 列出缺少的必填字段，或实际类型和预期类型不符的字段。每个 `path` 都使用 JSON Pointer，数组元素以索引定位。每条记录最多报告 64 个字段错误，超出时 `violations_truncated` 为 `true`。规则文件须为不超过 1 MiB 的 UTF-8 JSON，规则本身有错误时退出码为 `2`。

`integer` 使用 JSON 中数字的原始十进制写法校验。比如 `1.0` 和 `1e2` 都通过，而 `9007199254740993.5` 不会因浮点舍入而通过。直接调用规则库时，可用 `@json.parse` 的 `preserve_number_repr` 参数保留同样的精度。

## 导出合格记录

```sh
moon run cmd/check -- --schema examples/people.schema.json --clean clean.jsonl examples/people.jsonl
```

首次运行时，第 2 行缺少 `name` 且 `id` 类型错误，第 3 行 JSON 不完整。程序报告 2 条合格记录和 2 条坏行，退出码为 `1`。`clean.jsonl` 只包含第 1、4 行：

```jsonl
{"id":1,"name":"林"}
{"id":4,"name":"周"}
```

运行 `moon run cmd/check -- --schema examples/people.schema.json clean.jsonl` 复查导出文件，预期汇总为 `valid=2`、`invalid=0`，退出码为 `0`。再次导出时请指定新的输出文件名。

`--clean` 将通过全部校验的记录写到一个新文件，保留原始 JSON 字节并统一使用 LF。坏行报告和汇总仍出现在标准输出。扫描完成后才把临时输出复制到目标位置，已有同名文件会报错。

CLI 每次读取最多 64 KiB。单条记录限 1 MiB，行末的 LF 或 CRLF 不计入字节限制。超限后丢弃该行剩余字节，在下一行恢复。空行、BOM、无效 UTF-8 和无效 JSON 均报告为坏行。末行可省略换行符。

## 库接口

调用 `Scanner::new()` 创建会话，对每块字节调用 `feed`，到达文件末尾时调用一次 `finish`。`counts` 返回已经处理完毕的记录数量。扫描器不要求调用方在换行符或 UTF-8 字符边界处分块。

需要处理合格记录时，使用 `feed_records` 和 `finish_record`。两者按输入顺序返回记录和错误。合格记录包含解析后的 JSON、行号、行首字节位置，以及去掉行末换行符的原始字节。

`schema` 包可编译含 `type`、`properties`、`required` 和 `items` 的 JSON Schema Draft 2020-12 子集。调用 `Schema::validate` 校验解析后的值。错误用 [JSON Pointer](https://www.rfc-editor.org/rfc/rfc6901.html) 标记字段位置。规则存在无法识别的关键字时，编译会报错。

## 验证

[GitHub Actions](https://github.com/bingchen10086/jsonl-inspector/actions/workflows/ci.yml) 在推送和拉取请求时执行以下检查。也可以在仓库根目录逐条运行。

```sh
moon check
moon build cmd/check
moon test
node --test tests/cli.test.cjs
```

命令行测试验证数据导入后的输出字节、CI 的三种退出码，以及日志在遇到跨读取块的 UTF-8 字符、坏编码和超长行时的行为。测试也会模拟输入中途读取失败，检查临时输出是否清理。

### 大文件日志

```sh
moon build --release cmd/check
node bench/large-logs.cjs
```

脚本在临时目录生成 10 万行和 100 万行的日志，在各自中间放入一条损坏记录，再验证错误行号、字节偏移和最终汇总。报告给出输入字节数、CLI 从启动到退出的耗时，以及 CLI 进程的峰值 RSS（KiB）。生成日志所用时间和内存不计入测量。

## 许可证

使用 [MIT 许可证](LICENSE)。
