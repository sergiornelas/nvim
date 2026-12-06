return {
	"Mirsmog/real-icons.nvim",
	build = ":RealIconsInstallPack material",
	event = "VeryLazy",
	opts = {
		pack = "material",
		-- Kitty graphics protocol (not the kitty terminal): Rex supports it, but "auto"
		-- only detects Ghostty/Kitty and falls back to font icons
		-- Needs: brew install imagemagick
		backend = "kitty",
		integrations = {
			mini_files = true,
			snacks_picker = true,
			-- lualine custom integration
			lualine = false,
		},
	},
}
