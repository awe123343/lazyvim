return {
  {
    "mason-org/mason.nvim",
    opts = {
      ensure_installed = { "ktfmt", "ktlint" },
    },
  },
  {
    "stevearc/conform.nvim",
    opts = {
      formatters = {
        ktfmt = {
          prepend_args = { "--meta-style" },
        },
      },
      formatters_by_ft = {
        kotlin = { "ktfmt", "ktlint" },
      },
    },
  },
}
