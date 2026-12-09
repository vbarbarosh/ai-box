# This box

There is no sudo in this box. Ubuntu's packages install with

    apt-install <package>...

which runs `apt-get update` and `apt-get install -y --no-install-recommends`
as root, and nothing else: package names only, no options, files or
versions. What it installs lasts until the box ends; a tool needed in every
box belongs in ai-box's Dockerfile.
