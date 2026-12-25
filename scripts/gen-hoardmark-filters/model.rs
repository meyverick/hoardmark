//! Shared constants and records of the filter database generator.

/// The nine primary professions, in `ns.PROFESSIONS` order (bit `i` of a profession mask is
/// `1 << i`). Each is also the lower-case ForeverDB slug.
pub const PRIMARY: [&str; 9] = [
    "alchemy",
    "blacksmithing",
    "enchanting",
    "engineering",
    "herbalism",
    "leatherworking",
    "mining",
    "skinning",
    "tailoring",
];

/// All nine professions set: the largest valid profession mask.
pub const PROFESSION_ALL: u32 = (1 << PRIMARY.len()) - 1;

/// Every recipe profession slug: primary order first, then the three secondaries
/// (`cooking`, `first-aid`, `fishing`, recipes only, never in a reagent mask) at bits 9..=11.
pub const ALL_RECIPE_SLUGS: [&str; 12] = [
    "alchemy", "blacksmithing", "enchanting", "engineering", "herbalism", "leatherworking",
    "mining", "skinning", "tailoring", "cooking", "first-aid", "fishing",
];

/// The largest valid recipe bit (Fishing, bit 11).
pub const RECIPE_BIT_MAX: u32 = 1 << 11;

/// ForeverDB item qualities carried for class restrictions: Uncommon and above.
pub const ITEM_QUALITIES: [u32; 4] = [2, 3, 4, 5];

/// The nine classes in the order bit `i` of a class mask names (`1 << i`).
pub const CLASSES: [&str; 9] = [
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID",
];

/// All nine classes set: an item every class can use carries no gear rule.
pub const CLASS_ALL: u32 = (1 << CLASSES.len()) - 1;

/// Longest generated file, in lines (the module ceiling is 500).
pub const MAX_LINES: usize = 450;

/// The attribution line every generated file carries.
pub const ATTRIBUTION: &str = "Data from ForeverDB.net (https://foreverdb.net)";

/// The recipe bit of a ForeverDB slug over all twelve professions (primary bits 0..=8,
/// secondary bits 9..=11), `None` for anything else.
pub fn recipe_bit(slug: &str) -> Option<u32> {
    ALL_RECIPE_SLUGS
        .iter()
        .position(|p| p.eq_ignore_ascii_case(slug))
        .map(|i| 1 << i)
}

/// The class bit of a ForeverDB class name (`"Priest"`), `None` for an unknown class.
pub fn class_bit(name: &str) -> Option<u32> {
    CLASSES
        .iter()
        .position(|c| c.eq_ignore_ascii_case(name))
        .map(|i| 1 << i)
}

/// One crafted recipe as ForeverDB lists it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Recipe {
    pub spell: u64,
    /// Skill at which the recipe is learned (1 when ForeverDB gives none).
    pub skill: u32,
    pub reagents: Vec<u64>,
    /// Items that teach the recipe.
    pub recipe_items: Vec<u64>,
    pub profession: u32,
}

/// Everything the data files carry.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Database {
    /// Item id to the mask of primary professions whose recipes use it.
    pub reagents: std::collections::BTreeMap<u64, u32>,
    /// Recipe item id to `(spell, skill, profession bit)`.
    pub recipes: std::collections::BTreeMap<u64, (u64, u32, u32)>,
    /// `(item class, subclass)` to the mask of classes that can equip it; all-class rows are absent.
    pub gear: std::collections::BTreeMap<(u32, u32), u32>,
    /// Item id to the mask of classes its own restriction lists; unrestricted items are absent.
    pub itemclasses: std::collections::BTreeMap<u64, u32>,
    /// The ForeverDB build the data came from.
    pub build: String,
}
