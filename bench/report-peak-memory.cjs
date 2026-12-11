const { writeSync } = require("node:fs");

process.once("exit", () => {
  const metrics = { peak_rss_kib: process.resourceUsage().maxRSS };
  writeSync(2, JSON.stringify(metrics) + "\n");
});
