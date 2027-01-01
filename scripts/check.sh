#!/usr/bin/env bash
# check.sh runs what CI runs. Needs scripts/setup.sh first.
#
#   bash scripts/check.sh              everything below except mutants
#   bash scripts/check.sh generate     builds the plugins and regenerates every generated/ folder
#   bash scripts/check.sh test         typechecks, and runs the tests plain and with sanitizers
#   bash scripts/check.sh conformance  runs Connect's conformance suite, plain and with AddressSanitizer
#   bash scripts/check.sh consumer     uses the generated code from another repository, as a user would
#   bash scripts/check.sh mutants      checks that the tests notice each deliberate bug in mutants/ (edits files in place)
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/versions.sh"
if ! has_blood || ! has_buf || ! has_suite || ! has_connect_blood; then
	echo "needs Blood $BLOOD_VERSION, buf $BUF_VERSION, connectconformance $SUITE_VERSION and connect-blood: bash scripts/setup.sh" >&2
	exit 1
fi
cd "$root"
mkdir -p target
blood pkg fetch

build_plugins() {
	(cd "$tools/connect-blood" && export BLOOD_TOOLCHAIN=local && trap 'git checkout -- workspace.blood package.lock' EXIT && sed -i -e 's/toolchain: "0.0.26"/toolchain: "0.0.30"/' -e 's/Grant { via:/Grant { source: .Blood, via:/' workspace.blood && blood pkg lock && blood build protoc_gen_blood.main --release -o "$root/target/protoc-gen-blood")
	blood build protoc_gen_grpc.main --release -o target/protoc-gen-grpc-blood
}

generate() {
	build_plugins
	local folder
	for folder in example conformance; do (cd "$folder" && buf generate); done
}

# Generated files that don't match the plugin would leave the tests checking old code.
generated_is_current() {
	generate
	[[ -z $(git status --porcelain -- '**/generated/**') ]] || {
		echo "generated files are out of date; commit what \`check.sh generate\` wrote:" >&2
		git status --short -- '**/generated/**' >&2
		return 1
	}
}

tests() {
	blood check
	blood lint plugin/
	blood test plugin/ example/
	blood test example/ --asan
	blood test example/ --ubsan
}

# suite PROGRAM: a test listed as known to fail has to fail, so the lists stay true.
suite() {
	run_suite client "$1" client known-failing-client.txt
	run_suite server "$1" connection-server known-failing-server.txt
	run_suite server "$1" server known-failing-server.txt known-failing-reactor.txt
}

# run_suite MODE PROGRAM ARGUMENT LIST...  joins the lists, as connectconformance only reads the first one it is given.
run_suite() {
	local mode=$1 program=$2 argument=$3
	(cd conformance && cat "${@:4}") >target/known-failing.txt
	connectconformance --conf conformance/config.yaml --mode "$mode" --known-failing @target/known-failing.txt -- "$program" "$argument"
}

# The suite kills the servers, so here only the client is checked for leaks. `tests` checks the server for them.
conformance() {
	blood build conformance.main -o target/conformance
	suite target/conformance
	blood build --asan conformance.main -o target/conformance-asan
	suite target/conformance-asan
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
	conformance
	consumer
	;;
generate) generate ;;
test) tests ;;
conformance) conformance ;;
consumer) consumer ;;
mutants)
	blood build mutants.main -o target/mutants
	target/mutants
	;;
*)
	sed -n '2,9p' "${BASH_SOURCE[0]}" >&2
	exit 2
	;;
esac
