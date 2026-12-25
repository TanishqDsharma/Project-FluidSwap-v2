.PHONY: deps check demo local
deps:
	mkdir -p lib
	test -d lib/forge-std || git clone --depth 1 --branch v1.11.0 https://github.com/foundry-rs/forge-std lib/forge-std
	test -d lib/openzeppelin-contracts || git clone --depth 1 --branch v5.7.0 https://github.com/OpenZeppelin/openzeppelin-contracts lib/openzeppelin-contracts
check:
	forge fmt --check
	forge build
	forge test
demo:
	forge script script/Deploy.s.sol:LocalDemo
local:
	forge script script/Deploy.s.sol:LocalDemo --rpc-url http://127.0.0.1:8545 --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266 --unlocked --broadcast
