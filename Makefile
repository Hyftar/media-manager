PHONY: deploy dry hardware-config

deploy:
	nixos-rebuild switch \
		--no-reexec \
		--flake .#cia \
		--build-host hyftar@grosluxe.ca \
		--target-host hyftar@grosluxe.ca \
		--sudo \
		--ask-sudo-password

dry:
	nixos-rebuild dry-activate \
		--no-reexec \
		--flake .#cia \
		--build-host hyftar@grosluxe.ca \
		--target-host hyftar@grosluxe.ca \
		--sudo \
		--ask-sudo-password

# Fetch the hardware configuration generated on the server by nixos-generate-config.
hardware-config:
	ssh grosluxe.ca cat /etc/nixos/hardware-configuration.nix > hardware-configuration.nix
