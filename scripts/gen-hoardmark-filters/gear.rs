//! Gear class rules: which classes can equip each armor and weapon type at the level cap (60).
//! Authored from the published Classic proficiency tables; ForeverDB carries no such data.
//! The semantic is "can equip", not "usual wearer". Types every class can equip are absent.

use crate::model::{CLASSES, CLASS_ALL};
use std::collections::BTreeMap;

const ARMOR: u32 = 4;
const WEAPON: u32 = 2;

/// `(item class, subclass, classes)` for armor. Cloth and miscellaneous (rings, necks, trinkets,
/// cloaks, held items) are usable by everyone and so have no row.
const ARMOR_ROWS: [(u32, &[&str]); 7] = [
    (2, &["WARRIOR", "PALADIN", "HUNTER", "ROGUE", "SHAMAN", "DRUID"]), // leather
    (3, &["WARRIOR", "PALADIN", "HUNTER", "SHAMAN"]),                   // mail
    (4, &["WARRIOR", "PALADIN"]),                                       // plate
    (6, &["WARRIOR", "PALADIN", "SHAMAN"]),                             // shield
    (7, &["PALADIN"]),                                                  // libram
    (8, &["DRUID"]),                                                    // idol
    (9, &["SHAMAN"]),                                                   // totem
];

/// Weapon subclasses a class can wield, by class.
const WEAPON_SKILLS: [(&str, &[u32]); 9] = [
    ("WARRIOR", &[0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18]),
    ("PALADIN", &[0, 1, 4, 5, 6, 7, 8]),
    ("HUNTER", &[0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18]),
    ("ROGUE", &[2, 3, 4, 7, 13, 15, 16, 18]),
    ("PRIEST", &[4, 10, 15, 19]),
    ("SHAMAN", &[0, 1, 4, 5, 10, 13, 15]),
    ("MAGE", &[7, 10, 15, 19]),
    ("WARLOCK", &[7, 10, 15, 19]),
    ("DRUID", &[4, 5, 6, 10, 13, 15]),
];

fn class_bit(name: &str) -> u32 {
    CLASSES
        .iter()
        .position(|c| *c == name)
        .map_or(0, |i| 1 << i)
}

/// The gear table: `(item class, subclass)` to a class mask, omitting types every class can use
/// and types no class can use.
pub fn rows() -> BTreeMap<(u32, u32), u32> {
    let mut out = BTreeMap::new();
    for (subclass, classes) in ARMOR_ROWS {
        out.insert(
            (ARMOR, subclass),
            classes.iter().map(|c| class_bit(c)).fold(0, |a, b| a | b),
        );
    }
    let mut weapons: BTreeMap<u32, u32> = BTreeMap::new();
    for (class, skills) in WEAPON_SKILLS {
        for s in skills {
            *weapons.entry(*s).or_insert(0) |= class_bit(class);
        }
    }
    for (subclass, mask) in weapons {
        out.insert((WEAPON, subclass), mask);
    }
    out.retain(|_, mask| *mask != 0 && *mask != CLASS_ALL);
    out
}
