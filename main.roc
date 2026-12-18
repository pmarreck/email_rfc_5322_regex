platform ""
	requires {
		check! : List(U8) => U8,
		setup! : List(U8) => Bool
	}
	exposes [Host]
	packages {}
	provides { "roc_check": check_for_host!, "roc_setup": init_for_host! }
	hosted { "compile_regex": Host.compile!, "decode_string": Host.decode!, "match_regex": Host.run! }
	targets: {
		inputs_dir: "targets/",
		x64glibc: {
			inputs: [app],
			output: Archive,
		},
		arm64glibc: {
			inputs: [app],
			output: Archive,
		},
		arm64mac: {
			inputs: [app],
			output: Archive,
		},
	}

import Host

init_for_host! : List(U8) => Bool
init_for_host! = setup!

check_for_host! : List(U8) => U8
check_for_host! = check!
