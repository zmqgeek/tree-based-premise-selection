{pkgs}:
pkgs.mkShell {
  # 中文说明：
  # 这里只保留评测主线需要的工具：压缩包处理、LFS、Python/uv、Lean(elan)。
  packages = with pkgs; [
    xz
    fd
    git-lfs
    jq

    python311
    uv
    ruff
    ty

    elan
  ];

  shellHook = ''
    # 进入 shell 后自动准备 Git LFS 与 Python 虚拟环境，
    # 这样后续脚本可以直接使用 `uv run ...`。
    git lfs install

    cd tbps-be || exit 1
    if [ ! -d ".venv" ]; then
      uv venv
    fi
    source .venv/bin/activate
    cd ..

    # UV_PYTHON 固定为 Nix 提供的 Python，避免宿主环境污染。
    export UV_PYTHON="${pkgs.python311}"
    # Lean / Python 某些依赖会用到 zlib 动态库。
    export LD_LIBRARY_PATH="${pkgs.zlib}/lib:$LD_LIBRARY_PATH"
  '';
}
