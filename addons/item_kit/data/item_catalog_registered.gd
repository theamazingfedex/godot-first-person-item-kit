extends RefCounted
## The definitions added with ItemCatalog.register(), by id. Kept in their own
## script because `ItemCatalog.reload()` reaches Script.reload() (ItemCatalog
## names the script resource), which resets every static var of ItemCatalog;
## this script's static var isn't reset, so registered items survive and are
## added again after the next scan. Internal: use ItemCatalog.

static var defs := {}
