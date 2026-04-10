{
  # 中文说明：
  # 这个 flake 只负责提供开发环境，不再构建旧的 web/server 包。
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = {
    self,
    nixpkgs,
    flake-utils,
  }:
    flake-utils.lib.eachDefaultSystem (
      system: let
        pkgs = nixpkgs.legacyPackages.${system};
      in {
        formatter = pkgs.alejandra;
        # 主入口是开发 shell；仓库中的脚本默认都在该 shell 内运行。
        devShells.default = import ./pkgs/shell.nix {inherit pkgs;};
      }
    );
}
