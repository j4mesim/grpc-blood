# grpc-blood

- `plugin/` is `protoc-gen-grpc-blood`: Blood's own `proto.gen` writes the services (`.grpc.blood`), and this passes them on. `protoc_gen`, the plugin protocol, and `protoc-gen-blood`, which writes the messages, come from connect-blood.
- `example/` compiles and runs the generated code. Every `generated/` is output: run `bash scripts/check.sh generate`.
- `conformance/` holds the client and server that Connect's conformance suite drives against Go's gRPC. A test in `known-failing-*.txt` must fail, so remove its line once it passes, and update README.md. Why: the lists say what users can't rely on.
- `CONNECT_BLOOD_COMMIT` in `scripts/versions.sh` and the tag in `plugin/package.blood` name the same release. Why: the messages and services must agree on names.
- Only depend on released Blood (`source: .Blood`), never on its development branch. Why: that is what users have.
- A new behaviour gets a test, and a line in `mutants/` that breaks it. Why: a check no test notices can be lost silently.
- Verify with `bash scripts/check.sh`, and `bash scripts/check.sh mutants` on a clean checkout, as it edits files in place.
