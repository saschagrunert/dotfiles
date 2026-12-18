return {
  { "kylechui/nvim-surround", version = "*", event = "VeryLazy", opts = {} },
  { "tpope/vim-repeat", event = "VeryLazy" },
  {
    "tpope/vim-abolish",
    event = "VeryLazy",
    config = function()
      -- typos: off
      local abbreviations = {
        { "exlude", "exclude" },
        { "retrun", "return" },
        { "pritn", "print" },
        { "teh", "the" },
        { "liek", "like" },
        { "liekwise", "likewise" },
        { "moer", "more" },
        { "lenght", "length" },
        { "afterword{,s}", "afterward{}" },
        { "anomol{y,ies}", "anomal{}" },
        { "austrail{a,an,ia,ian}", "austral{ia,ian}" },
        { "cal{a,e}nder{,s}", "cal{e}ndar{}" },
        { "{c,m}arraige{,s}", "{}arriage{}" },
        { "{,in}consistan{cy,cies,t,tly}", "{}consisten{}" },
        { "delimeter{,s}", "delimiter{}" },
        { "{,non}existan{ce,t}", "{}existen{}" },
        { "despara{te,tely,tion}", "despera{}" },
        { "d{e,i}screp{e,a}nc{y,ies}", "d{i}screp{a}nc{}" },
        { "euphamis{m,ms,tic,tically}", "euphemis{}" },
        { "hense", "hence" },
        { "{,re}impliment{,s,ing,ed,ation}", "{}implement{}" },
        { "improvment{,s}", "improvement{}" },
        { "inherant{,ly}", "inherent{}" },
        { "lastest", "latest" },
        { "{les,compar,compari}sion{,s}", "{les,compari,compari}son{}" },
        { "{,un}nec{ce,ces,e}sar{y,ily}", "{}nec{es}sar{}" },
        { "{,un}orgin{,al}", "{}origin{}" },
        { "persistan{ce,t,tly}", "persisten{}" },
        { "referesh{,es}", "refresh{}" },
        { "{,ir}releven{ce,cy,t,tly}", "{}relevan{}" },
        { "rec{co,com,o}mend{,s,ed,ing,ation}", "rec{om}mend{}" },
        { "reproducable", "reproducible" },
        { "resouce{,s}", "resource{}" },
        { "restraunt{,s}", "restaurant{}" },
        { "seperat{e,es,ed,ing,ely,ion,ions,or}", "separat{}" },
        { "segument{,s,ed,ation}", "segment{}" },
        { "Tqbf", "The quick brown fox jumps over the lazy dog." },
        {
          "Lipsum",
          "Lorem ipsum dolor sit amet, consetetur sadipscing elitr, sed diam nonumy eirmod tempor invidunt ut labore et dolore magna aliquyam erat, sed diam voluptua.",
        },
      }
      -- typos: on
      for _, pair in ipairs(abbreviations) do
        vim.cmd("Abolish " .. pair[1] .. " " .. pair[2])
      end
    end,
  },
  {
    "tpope/vim-eunuch",
    -- Loaded with files so its autocmds can chmod +x files that get a shebang
    event = { "BufReadPost", "BufNewFile" },
    cmd = {
      "Cfind",
      "Chmod",
      "Clocate",
      "Copy",
      "Delete",
      "Duplicate",
      "Lfind",
      "Llocate",
      "Mkdir",
      "Move",
      "Remove",
      "Rename",
      "SudoEdit",
      "SudoWrite",
      "Unlink",
      "Wall",
    },
  },
  { "tommcdo/vim-exchange", keys = { "cx", { "X", mode = "v" } } },
  {
    "tpope/vim-speeddating",
    keys = { "<C-a>", "<C-x>" },
    config = function()
      vim.cmd("SpeedDatingFormat %d.%m.%y")
      vim.cmd("SpeedDatingFormat %d.%m.%Y")
      vim.cmd("SpeedDatingFormat %d/%m/%y")
      vim.cmd("SpeedDatingFormat %d/%m/%Y")
      vim.cmd("SpeedDatingFormat %d-%m-%y")
      vim.cmd("SpeedDatingFormat %d-%m-%Y")
    end,
  },
  { "tpope/vim-unimpaired", event = "VeryLazy" },
  { "wellle/targets.vim", event = "VeryLazy" },
  {
    "windwp/nvim-autopairs",
    event = "InsertEnter",
    opts = {},
  },
  {
    "zirrostig/vim-schlepp",
    keys = {
      { "<leader>sk", "<Plug>SchleppUp", mode = "v", desc = "Move selection up" },
      { "<leader>sj", "<Plug>SchleppDown", mode = "v", desc = "Move selection down" },
      { "<leader>sh", "<Plug>SchleppLeft", mode = "v", desc = "Move selection left" },
      { "<leader>sl", "<Plug>SchleppRight", mode = "v", desc = "Move selection right" },
      { "<S-up>", "<Plug>SchleppIndentUp", mode = "v", desc = "Move selection up (indent)" },
      { "<S-down>", "<Plug>SchleppIndentDown", mode = "v", desc = "Move selection down (indent)" },
      -- <leader>d prefix instead of D so plain visual D does not wait for timeoutlen
      { "<leader>dk", "<Plug>SchleppDupUp", mode = "v", desc = "Duplicate selection up" },
      { "<leader>dj", "<Plug>SchleppDupDown", mode = "v", desc = "Duplicate selection down" },
      { "<leader>dh", "<Plug>SchleppDupLeft", mode = "v", desc = "Duplicate selection left" },
      { "<leader>dl", "<Plug>SchleppDupRight", mode = "v", desc = "Duplicate selection right" },
    },
  },
}
