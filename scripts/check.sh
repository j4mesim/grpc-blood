#!/usr/bin/env bash
# check.sh runs what CI runs. Needs scripts/setup.sh first.
#
#   bash scripts/check.sh              everything below except mutants
#   bash scripts/check.sh generate     builds the plugins and regenerates example/generated
#   bash scripts/check.sh test         typechecks, and runs the tests plain and with sanitizers
#   bash scripts/check.sh consumer     uses the generated code from another repository, as a user would
#   bash scripts/check.sh mutants      checks that the tests notice each deliberate bug in mutants/ (edits files in place)
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/versions.sh"
if ! has_blood || ! has_buf || ! has_connect_blood; then
	echo "needs Blood $BLOOD_VERSION, buf $BUF_VERSION and connect-blood: bash scripts/setup.sh" >&2
	exit 1
fi
cd "$root"
mkdir -p target
blood pkg fetch

build_plugins() {
	(cd "$tools/connect-blood" && blood pkg fetch && blood build protoc_gen_blood.main --release -o "$root/target/protoc-gen-blood")
	blood build protoc_gen_grpc.main --release -o target/protoc-gen-grpc-blood
}

generate() {
	build_plugins
	(cd example && buf generate)
}

# Generated files that don't match the plugin would leave the tests checking old code.
generated_is_current() {
	generate
	[[ -z $(git status --porcelain -- example/generated) ]] || {
		echo "generated files are out of date; commit what \`check.sh generate\` wrote:" >&2
		git status --short -- example/generated >&2
		return 1
	}
}

tests() {
	blood check
	blood lint plugin/
	blood test plugin/ example/
	LSAN_OPTIONS=suppressions=$root/example/lsan.supp blood test example/ --asan
	blood test example/ --ubsan
}

# `needs` can ask for more than README.md's package.blood grants.
consumer() {
	build_plugins
	local folder
	folder=$(mktemp -d)
	mkdir -p "$folder/src"
	cp -R example/proto example/buf.yaml "$folder"
	cp example/*_tests.blood "$folder/src"
	sed -e "s|\.\./target/|$root/target/|" -e 's|out: generated|out: src/generated|' example/buf.gen.yaml >"$folder/buf.gen.yaml"
	{
		printf 'Package {\n    name: "example"\n    src: "src"\n    test_caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler]\n'
		sed -n '/^deps: \[/,/^```/p' README.md | grep -v '^```'
		printf '}\n'
	} >"$folder/package.blood"
	(cd "$folder" && buf generate && blood pkg lock && blood check && blood test)
}

case ${1:-all} in
all)
	generated_is_current
	tests
	consumer
	;;
generate) generate ;;
test) tests ;;
consumer) consumer ;;
mutants)
	blood build mutants.main -o target/mutants
	target/mutants
	;;
*)
	sed -n '2,8p' "${BASH_SOURCE[0]}" >&2
	exit 2
	;;
esac
