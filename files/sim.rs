
#[cfg(test)]
mod sim {
    use super::*;
    pub static V: std::sync::atomic::AtomicU8 = std::sync::atomic::AtomicU8::new(0);
    pub fn extra(held: bool, keycode: u16) -> bool {
        match V.load(std::sync::atomic::Ordering::Relaxed) { 0 => false, 1 => keycode > MAX_X11_KEYCODE, _ => !held && keycode > MAX_X11_KEYCODE }
    }
    fn typed(state: &mut State, first: &[u16], m: &LayoutKey) -> Option<char> {
        let enigo::Key::Raw(k) = m.key else { return None };
        for x in first.iter().chain(&m.modifiers) { state.update_key(*x, xkb::xkb_key_direction::XKB_KEY_DOWN); }
        let s = state.symbol(k);
        for x in m.modifiers.iter().rev().chain(first) { state.update_key(*x, xkb::xkb_key_direction::XKB_KEY_UP); }
        state.set_modifiers(0, 0);
        char::from_u32(unsafe { (state.keymap.api.xkb_keysym_to_utf32)(s) }).filter(|c| *c != '\0')
    }
    #[test]
    fn all_layouts() {
        let mut files: Vec<_> = std::fs::read_dir(std::env::var("MAPS").unwrap()).unwrap().map(|e| e.unwrap().path()).collect();
        files.sort();
        let (mut n, mut bad) = (0, 0);
        // per version: characters typed wrongly, missing, above 255 | shortcuts with Shift held that differ from master
        let mut sum = [[0usize; 4]; 3];
        for f in &files {
            let name = f.file_stem().unwrap().to_string_lossy().to_string();
            let source = || source::Source::Wayland { keymap: [std::fs::read(f).unwrap(), vec![0]].concat(), group: Some(0) };
            let maps: Vec<Keymap> = (0..3u8).filter_map(|v| { V.store(v, std::sync::atomic::Ordering::Relaxed); Keymap::load(&source()).ok() }).collect();
            if maps.len() != 3 { bad += 1; println!("SIM cannot load {name}"); continue; }
            n += 1;
            let map = XkbKeymap::open(&source()).unwrap();
            let mut state = State::new(&map).unwrap();
            let shift = state.modifier(&[keysyms::Shift_L, keysyms::Shift_R]).map(|m| m.keycode);
            let held: Vec<u16> = shift.into_iter().collect();
            let mut line = [vec![], vec![], vec![]];
            for v in 0..3 {
                for (c, m) in &maps[0].maps[0] {
                    match maps[v].maps[0].get(c) {
                        None => { sum[v][1] += 1; println!("SIM {name}: version {v} lacks {c}"); }
                        Some(x) => {
                            if typed(&mut state, &[], x) != Some(*c) { sum[v][0] += 1; if v > 0 && typed(&mut state, &[], m) == Some(*c) { println!("SIM {name}: version {v} types {c} wrongly"); } }
                            if matches!(x.key, enigo::Key::Raw(k) if k > 255) { sum[v][2] += 1; }
                        }
                    }
                }
                // resolve() with Shift held
                let get = |v: usize, c: char| maps[v].maps[SHIFT_BIT].get(&c).or_else(|| maps[v].maps[0].get(&c)).cloned();
                for c in (' '..='~').chain(['€', '£']).filter(|c| !c.is_alphabetic()) {
                    let Some(x) = get(v, c) else { continue };
                    let Some(m) = get(0, c) else { continue };
                    let (a, b) = (typed(&mut state, &held, &m), typed(&mut state, &held, &x));
                    if a != b { sum[v][3] += 1; line[v].push(format!("{c}: {} -> {}", a.unwrap_or('?'), b.unwrap_or('?'))); }
                }
            }
            for v in 1..3 { if !line[v].is_empty() { println!("SHIFT {name}: version {v} {}", line[v].join(", ")); } }
        }
        println!("TOTAL layouts {n}, not loadable {bad}");
        for (v, s) in ["master", "PR", "PR + held_shift"].iter().zip(sum) { println!("TOTAL {v}: typed wrongly {}, missing {}, above 255 {} | shortcuts with Shift held unlike master {}", s[0], s[1], s[2], s[3]); }
    }
}
