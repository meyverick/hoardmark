//! A literal-only Lua reader: tokens and table constructors, never execution. Anything that is
//! not a literal (a name used as a value, a call, an operator) is refused, so a hand-edited or
//! hostile saved-variables file can describe data but can never run code here.

/// One literal Lua value. Table fields keep source order; positional fields carry their
/// 1-based numeric key, exactly as the client writes them.
#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Nil,
    Bool(bool),
    Number(f64),
    Str(String),
    Table(Vec<(Value, Value)>),
}

impl Value {
    /// The field `key` of a table value, if present.
    pub fn get(&self, key: &str) -> Option<&Value> {
        match self {
            Value::Table(fields) => fields
                .iter()
                .find(|(k, _)| matches!(k, Value::Str(s) if s == key))
                .map(|(_, v)| v),
            _ => None,
        }
    }

    /// This value as an unsigned integer: a whole, non-negative, exactly representable number.
    pub fn as_u64(&self) -> Option<u64> {
        match self {
            Value::Number(n) if n.fract() == 0.0 && *n >= 0.0 && *n <= 9_007_199_254_740_992.0 => {
                Some(*n as u64)
            }
            _ => None,
        }
    }

    /// This value as a string.
    pub fn as_str(&self) -> Option<&str> {
        match self {
            Value::Str(s) => Some(s),
            _ => None,
        }
    }

    /// This value's table fields, if it is a table.
    pub fn as_table(&self) -> Option<&[(Value, Value)]> {
        match self {
            Value::Table(fields) => Some(fields),
            _ => None,
        }
    }

    /// The string list a table holds positionally (`{ "a", "b" }`), in index order.
    pub fn string_list(&self) -> Option<Vec<String>> {
        let fields = self.as_table()?;
        let mut items: Vec<(u64, String)> = Vec::new();
        for (key, value) in fields {
            items.push((key.as_u64()?, value.as_str()?.to_string()));
        }
        items.sort_by_key(|(index, _)| *index);
        Some(items.into_iter().map(|(_, s)| s).collect())
    }

    /// A short rendering of a key, for diagnostics and deterministic ordering.
    pub fn key_text(&self) -> String {
        match self {
            Value::Str(s) => s.clone(),
            Value::Number(n) => {
                if n.fract() == 0.0 && n.abs() <= 9_007_199_254_740_992.0 {
                    format!("{}", *n as i64)
                } else {
                    format!("{n}")
                }
            }
            Value::Bool(b) => b.to_string(),
            Value::Nil => "nil".to_string(),
            Value::Table(_) => "<table>".to_string(),
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
enum Tok {
    Minus,
    LBrace,
    RBrace,
    LBracket,
    RBracket,
    Eq,
    Comma,
    Semi,
    Dot,
    Str(String),
    Num(f64),
    Ident(String),
}

struct Lexer {
    chars: Vec<char>,
    pos: usize,
}

impl Lexer {
    fn new(text: &str) -> Self {
        Lexer {
            chars: text.chars().collect(),
            pos: 0,
        }
    }

    fn peek(&self) -> Option<char> {
        self.chars.get(self.pos).copied()
    }

    fn bump(&mut self) -> Option<char> {
        let c = self.peek()?;
        self.pos += 1;
        Some(c)
    }

    /// Whitespace and `--` comments (line and long-bracket block), which the client and the
    /// curated file both carry.
    fn skip_space(&mut self) -> Result<(), String> {
        loop {
            match self.peek() {
                Some(c) if c.is_whitespace() => {
                    self.pos += 1;
                }
                Some('-') if self.chars.get(self.pos + 1) == Some(&'-') => {
                    self.pos += 2;
                    if self.peek() == Some('[') {
                        match self.long_bracket_level() {
                            Some(level) => self.skip_long_bracket(level)?,
                            None => self.skip_line_comment(),
                        }
                    } else {
                        self.skip_line_comment();
                    }
                }
                _ => return Ok(()),
            }
        }
    }

    fn long_bracket_level(&self) -> Option<usize> {
        let mut level = 0;
        let mut i = self.pos + 1;
        while self.chars.get(i) == Some(&'=') {
            level += 1;
            i += 1;
        }
        (self.chars.get(i) == Some(&'[')).then_some(level)
    }

    fn skip_long_bracket(&mut self, level: usize) -> Result<(), String> {
        // Consume the opening bracket run, then everything to the matching close.
        self.pos += 1;
        while self.peek() == Some('=') {
            self.pos += 1;
        }
        self.pos += 1; // the second '['
        loop {
            match self.bump() {
                None => return Err("unterminated long comment".into()),
                Some(']') => {
                    let mut eq = 0;
                    while self.peek() == Some('=') {
                        eq += 1;
                        self.pos += 1;
                    }
                    if eq == level && self.peek() == Some(']') {
                        self.pos += 1;
                        return Ok(());
                    }
                }
                Some(_) => {}
            }
        }
    }

    fn skip_line_comment(&mut self) {
        while let Some(c) = self.peek() {
            if c == '\n' {
                break;
            }
            self.pos += 1;
        }
    }

    fn string(&mut self, quote: char) -> Result<String, String> {
        let mut out = String::new();
        loop {
            match self.bump() {
                None => return Err("unterminated string".into()),
                Some(c) if c == quote => return Ok(out),
                Some('\n') => return Err("newline in string".into()),
                Some('\\') => out.push(self.escape()?),
                Some(c) => out.push(c),
            }
        }
    }

    fn escape(&mut self) -> Result<char, String> {
        const SIMPLE: [(char, char); 10] = [
            ('a', '\x07'), ('b', '\x08'), ('f', '\x0c'), ('n', '\n'), ('r', '\r'),
            ('t', '\t'), ('v', '\x0b'), ('\\', '\\'), ('"', '"'), ('\'', '\''),
        ];
        if let Some(c) = self.peek() {
            if let Some((_, value)) = SIMPLE.iter().find(|(key, _)| *key == c) {
                self.pos += 1;
                return Ok(*value);
            }
        }
        match self.bump() {
            Some('x') => {
                let hex: String = (0..2).filter_map(|_| self.bump()).collect();
                let byte = u32::from_str_radix(&hex, 16).map_err(|_| "bad \\x escape".to_string())?;
                char::from_u32(byte).ok_or_else(|| "bad \\x escape".to_string())
            }
            Some(c) if c.is_ascii_digit() => {
                let mut value = match c.to_digit(10) {
                    Some(d) => d,
                    None => 0,
                };
                for _ in 0..2 {
                    match self.peek() {
                        Some(d) if d.is_ascii_digit() => {
                            let digit = match d.to_digit(10) {
                                Some(v) => v,
                                None => 0,
                            };
                            value = value * 10 + digit;
                            self.pos += 1;
                        }
                        _ => break,
                    }
                }
                char::from_u32(value).ok_or_else(|| "bad \\ddd escape".to_string())
            }
            Some(c) => Err(format!("unsupported escape `\\{c}` in string")),
            None => Err("unterminated string".into()),
        }
    }

    fn number(&mut self, first: char) -> Result<Tok, String> {
        let mut text = String::new();
        let mut c = first;
        if first == '0' && self.peek() == Some('x') {
            self.pos += 1;
            text.push_str("0x");
            while let Some(d) = self.peek().filter(|d| d.is_ascii_hexdigit()) {
                text.push(d);
                self.pos += 1;
            }
            let value = u64::from_str_radix(text.trim_start_matches("0x"), 16)
                .map_err(|_| format!("bad number `{text}`"))?;
            return Ok(Tok::Num(value as f64));
        }
        loop {
            text.push(c);
            c = match self.peek() {
                Some(d) if d.is_ascii_digit() || d == '.' => {
                    self.pos += 1;
                    d
                }
                Some(d @ ('e' | 'E')) => {
                    self.pos += 1;
                    text.push(d);
                    match self.peek() {
                        Some(sign @ ('+' | '-')) => {
                            self.pos += 1;
                            sign
                        }
                        Some(d) if d.is_ascii_digit() => {
                            self.pos += 1;
                            d
                        }
                        _ => return Err(format!("bad number `{text}`")),
                    }
                }
                _ => break,
            };
        }
        text.parse::<f64>()
            .map(Tok::Num)
            .map_err(|_| format!("bad number `{text}`"))
    }

    fn token(&mut self) -> Result<Tok, String> {
        self.skip_space()?;
        match self.bump() {
            None => Err("unexpected end of file".into()),
            Some('{') => Ok(Tok::LBrace),
            Some('}') => Ok(Tok::RBrace),
            Some('[') => Ok(Tok::LBracket),
            Some(']') => Ok(Tok::RBracket),
            Some('=') => Ok(Tok::Eq),
            Some(',') => Ok(Tok::Comma),
            Some(';') => Ok(Tok::Semi),
            Some('.') => match self.peek() {
                Some(d) if d.is_ascii_digit() => {
                    self.pos += 1;
                    self.number(d)
                }
                _ => Ok(Tok::Dot),
            },
            Some('-') => Ok(Tok::Minus),
            Some(q @ ('"' | '\'')) => Ok(Tok::Str(self.string(q)?)),
            Some(c) if c.is_ascii_digit() => self.number(c),
            Some(c) if c.is_ascii_alphabetic() || c == '_' => {
                let mut name = String::new();
                let mut cur = c;
                loop {
                    name.push(cur);
                    match self.peek() {
                        Some(d) if d.is_ascii_alphanumeric() || d == '_' => {
                            self.pos += 1;
                            cur = d;
                        }
                        _ => break,
                    }
                }
                Ok(Tok::Ident(name))
            }
            Some(c) => Err(format!("unexpected character `{c}`")),
        }
    }

    fn all(text: &str) -> Result<Vec<Tok>, String> {
        let mut lexer = Lexer::new(text);
        let mut out = Vec::new();
        loop {
            lexer.skip_space()?;
            if lexer.peek().is_none() {
                return Ok(out);
            }
            out.push(lexer.token()?);
        }
    }
}

struct Parser {
    toks: Vec<Tok>,
    pos: usize,
}

impl Parser {
    fn peek(&self) -> Option<&Tok> {
        self.toks.get(self.pos)
    }

    fn next(&mut self) -> Option<Tok> {
        let tok = self.toks.get(self.pos).cloned();
        if tok.is_some() {
            self.pos += 1;
        }
        tok
    }

    fn expect(&mut self, tok: &Tok) -> Result<(), String> {
        match self.next() {
            Some(found) if &found == tok => Ok(()),
            other => Err(format!("expected {tok:?}, found {other:?}")),
        }
    }

    fn value(&mut self) -> Result<Value, String> {
        match self.next() {
            Some(Tok::LBrace) => self.table(),
            Some(Tok::Str(s)) => Ok(Value::Str(s)),
            Some(Tok::Num(n)) => Ok(Value::Number(n)),
            Some(Tok::Minus) => match self.next() {
                Some(Tok::Num(n)) => Ok(Value::Number(-n)),
                other => Err(format!("expected a number after `-`, found {other:?}")),
            },
            Some(Tok::Ident(name)) => match name.as_str() {
                "true" => Ok(Value::Bool(true)),
                "false" => Ok(Value::Bool(false)),
                "nil" => Ok(Value::Nil),
                other => Err(format!(
                    "non-literal value `{other}` refused: saved data is parsed, never executed"
                )),
            },
            other => Err(format!("expected a literal value, found {other:?}")),
        }
    }

    fn table(&mut self) -> Result<Value, String> {
        let mut fields: Vec<(Value, Value)> = Vec::new();
        let mut positional: u64 = 1;
        loop {
            match self.peek() {
                Some(Tok::RBrace) => {
                    self.pos += 1;
                    return Ok(Value::Table(fields));
                }
                None => return Err("unterminated table".into()),
                _ => {}
            }
            // `[key] = value`, `name = value`, or a positional value.
            let keyed = match self.peek().cloned() {
                Some(Tok::LBracket) => {
                    self.pos += 1;
                    let key = self.value()?;
                    self.expect(&Tok::RBracket)?;
                    self.expect(&Tok::Eq)?;
                    Some(key)
                }
                Some(Tok::Ident(name))
                    if matches!(self.toks.get(self.pos + 1), Some(Tok::Eq)) =>
                {
                    self.pos += 2;
                    Some(Value::Str(name))
                }
                _ => None,
            };
            let value = self.value()?;
            match keyed {
                Some(key) => fields.push((key, value)),
                None => {
                    fields.push((Value::Number(positional as f64), value));
                    positional += 1;
                }
            }
            match self.next() {
                Some(Tok::Comma) | Some(Tok::Semi) => {}
                Some(Tok::RBrace) => return Ok(Value::Table(fields)),
                other => return Err(format!("expected `,` or `}}` in table, found {other:?}")),
            }
        }
    }

    /// A dotted or simple assignment target; the last segment is the assignment name.
    fn target(&mut self) -> Result<String, String> {
        let mut name = match self.next() {
            Some(Tok::Ident(name)) => name,
            other => return Err(format!("expected an assignment name, found {other:?}")),
        };
        loop {
            match self.peek() {
                Some(Tok::Dot) => {
                    self.pos += 1;
                    match self.next() {
                        Some(Tok::Ident(part)) => name = part,
                        other => return Err(format!("expected a name after `.`, found {other:?}")),
                    }
                }
                Some(Tok::LBracket) => {
                    self.pos += 1;
                    let key = self.value()?;
                    self.expect(&Tok::RBracket)?;
                    name = key.key_text();
                }
                _ => return Ok(name),
            }
        }
    }

    /// Skips a `local name = <dotted reference>` line (the curated file's namespace
    /// binding); it is plumbing, not data, and its right-hand side is a name, not a literal.
    fn local_binding(&mut self) -> Result<bool, String> {
        if !matches!(self.peek(), Some(Tok::Ident(name)) if name == "local") {
            return Ok(false);
        }
        self.pos += 1;
        match self.next() {
            Some(Tok::Ident(_)) => {}
            other => return Err(format!("expected a name after `local`, found {other:?}")),
        }
        self.expect(&Tok::Eq)?;
        match self.next() {
            Some(Tok::Ident(_)) => {}
            other => return Err(format!("expected a reference after `local ... =`, found {other:?}")),
        }
        while matches!(self.peek(), Some(Tok::Dot)) {
            self.pos += 1;
            match self.next() {
                Some(Tok::Ident(_)) => {}
                other => return Err(format!("expected a name after `.`, found {other:?}")),
            }
        }
        Ok(true)
    }

    fn file(&mut self) -> Result<Vec<(String, Value)>, String> {
        let mut out = Vec::new();
        while self.peek().is_some() {
            if matches!(self.peek(), Some(Tok::Semi)) {
                self.pos += 1;
                continue;
            }
            if self.local_binding()? {
                continue;
            }
            let name = self.target()?;
            self.expect(&Tok::Eq)?;
            let value = self.value()?;
            out.push((name, value));
            if matches!(self.peek(), Some(Tok::Semi)) {
                self.pos += 1;
            }
        }
        Ok(out)
    }
}

/// Parses a whole saved-variables (or curated) file into `(assignment name, value)` pairs.
/// Only literal assignments are accepted; see the module note.
pub fn parse_assignments(text: &str) -> Result<Vec<(String, Value)>, String> {
    let toks = Lexer::all(text)?;
    Parser { toks, pos: 0 }.file()
}
