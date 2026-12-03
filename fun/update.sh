function update () {
	brew update
	brew outdated
	brew outdated --cask
	brew upgrade
	brew cleanup
	uv pip install -U $(uv pip freeze | cut -d= -f1)
	mas upgrade
	softwareupdate -i -a
}
