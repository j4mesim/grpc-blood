# grpc-blood

[![release](https://img.shields.io/github/v/release/j4mesim/grpc-blood.svg)](https://github.com/j4mesim/grpc-blood/releases)
[![license](https://img.shields.io/github/license/j4mesim/grpc-blood.svg)](LICENSE)
[![CI](https://github.com/j4mesim/grpc-blood/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/j4mesim/grpc-blood/actions/workflows/ci.yml)

A `buf` and `protoc` plugin that writes [gRPC](https://grpc.io) clients and servers for [Blood](https://github.com/anomalyco/blood). It wraps the generator that comes with Blood, and the code it writes calls Blood's own `grpc` package.

## Limitations

- **Pre-alpha**, like Blood itself. APIs will change, and nobody has audited it.
- **Written mostly by AI.** No person has reviewed every line.
- **Only Blood 0.0.19 and proto3 schemas** are tested, on Linux x86-64.
- **A thin wrapper.** The generator and the gRPC implementation are Blood's, so their bugs and limits are too. This adds a protoc plugin around them.
- **Not tested against other gRPC implementations.** The tests call a generated server with a generated client.
- **A server needs a port of its own.** Blood serves gRPC over HTTP/2 and its web apps, Connect's included, over HTTP/1.1.
- **Some names are refused:** those that clash with generated ones, such as a message `PetsClient` beside a service `Pets`, or methods `Foo` and `RpcFoo` in one service.
- **Some names give code that doesn't compile.** Blood keeps the namespaces `grpc`, `proto`, `http` and `std` for its own packages, so a schema in `grpc.health.v1` can't be used. Nor can a method named `_1`, or `Self` beside `SelfPending`.
- **Messages without a package can be mixed up.** If the package that uses one has a message of the same name, the generated code uses that one instead, without an error. Give every file a package.
- **Generate all files of a package together**, as `buf generate` does. They share code that is written only once.

Not affiliated with Blood or gRPC.

The messages come from `protoc-gen-blood` in [connect-blood](https://github.com/j4mesim/connect-blood), so one schema can serve gRPC and Connect with the same types.

## Set up

Build this plugin, and the one for messages:

```sh
git clone https://github.com/j4mesim/grpc-blood && cd grpc-blood
blood pkg fetch
blood build protoc_gen_grpc.main --release -o protoc-gen-grpc-blood

git clone --branch v0.5.1 https://github.com/j4mesim/connect-blood && cd connect-blood
blood pkg fetch
blood build protoc_gen_blood.main --release -o protoc-gen-blood
```

Point [buf](https://buf.build/docs/cli/) at both in `buf.gen.yaml`, then run `buf generate`:

```yaml
version: v2
plugins:
  - local: /path/to/protoc-gen-blood
    out: src/generated
    include_imports: true
    include_wkt: true
  - local: /path/to/protoc-gen-grpc-blood
    out: src/generated
    include_imports: true
    include_wkt: true
```

`protoc-gen-blood` writes `.pb.blood`; `protoc-gen-grpc-blood` writes `.grpc.blood`, in the same namespace. They need these in your `package.blood`:

```blood
deps: [
    Dep { name: "grpc", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    Dep { name: "http", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    Dep { name: "proto", source: .Blood, caps: [] }
]
grants: [
    Grant { via: ["http", "schedule"], caps: [.Clock] }
    Grant { via: ["http", "tls"], caps: [.Fs] }
    Grant { via: ["http", "tls.io"], caps: [.Fs, .Net] }
]
```

Then run `blood pkg lock`.

## Use

A server implements the trait generated for its service. This one has a single method, `GetPet`:

```blood
struct Shelter {}

impl pets.v1.PetsServer for Shelter {
    fn rpc_get_pet(mut _s: Shelter, mut _ctx: grpc.ServerContext, req: pets.v1.GetPetRequest) -> Option<pets.v1.Pet> fails { grpc.Status } {
        .Some(pets.v1.Pet { pet_id: req.pet_id, name: "Rex" })
    }

    /// Runs once the call is over, however it ended.
    fn rpc_get_pet_close(mut _s: Shelter, _ctx: grpc.ServerContext, _end: grpc.ServerEnd) {}
}

grpc.serve_reactor(0x7f00_0001, 8080, 1, { _worker => pets.v1.PetsDispatcher.new(Shelter {}) })?
```

A client owns one HTTP/2 connection:

```blood
let config = grpc.ChannelConfig.cleartext("127.0.0.1", 8080)?.with_private_ips()
let client = pets.v1.PetsClient.new(grpc.Channel.open(move config)?)
defer pets.v1.PetsClient.close(move client)
let pet = client.get_pet(pets.v1.GetPetRequest { pet_id: 7 })?
```

[`example/grpc_tests.blood`](example/grpc_tests.blood) has a client and server for every shape of call, including both sides streaming at once. Blood's [`grpc` README](https://github.com/anomalyco/blood/tree/v0.0.19/pkg/grpc) covers TLS, limits, deadlines and compression.

## Work on it

```sh
bash scripts/setup.sh           # installs the pinned Blood, buf and connect-blood into target/
bash scripts/check.sh           # everything CI runs, except:
bash scripts/check.sh mutants   # adds one deliberate bug at a time and checks that a test notices
```
