#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)
cd "$ROOT"

echo "== Validate shell scripts =="
while IFS= read -r -d '' file; do
  bash -n "$file"
  printf 'OK %s\n' "$file"
done < <(find scripts -type f -name '*.sh' -print0)
bash -n diy-part1.sh
bash -n diy-part2.sh
python3 -m json.tool config/devices.json >/dev/null

echo "== Validate workflow YAML and embedded Bash =="
ruby -ryaml -rtempfile -e '
path = ARGV.fetch(0)
doc = YAML.load_file(path)
jobs = doc.fetch("jobs")
%w[validate prepare toolchain build publish cleanup].each do |name|
  abort "Missing workflow job: #{name}" unless jobs.key?(name)
end
abort "Build job must depend on toolchain" unless jobs.fetch("build").fetch("needs").include?("toolchain")
jobs.each do |job_name, job|
  Array(job["steps"]).each_with_index do |step, index|
    next unless step["run"]
    script = step["run"].gsub(/\$\{\{.*?\}\}/m, "GH_EXPRESSION")
    Tempfile.create(["workflow-step-", ".sh"]) do |file|
      file.write(script)
      file.flush
      unless system("bash", "-n", file.path)
        abort "Bash syntax error in workflow job #{job_name}, step #{index + 1}: #{step["name"] || "unnamed"}"
      end
    end
  end
end
puts "Workflow YAML and all embedded Bash steps passed syntax checks."
' .github/workflows/ponwrt-builder.yml
