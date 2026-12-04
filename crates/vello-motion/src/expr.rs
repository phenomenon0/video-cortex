//! Zero-dependency reactive expression evaluator, `{{ expr }}` template engine,
//! and semantic world color theme resolver for `vello-motion`.

use anyhow::{Result, anyhow, bail};
use std::collections::HashMap;
use std::fmt;

/// Maximum recursive descent depth to guard against malformed nested inputs.
const MAX_PARSE_DEPTH: usize = 128;

/// Dynamic scalar value produced by [`eval_expr`].
#[derive(Debug, Clone, PartialEq)]
pub enum ExprValue {
    Num(f64),
    Str(String),
    Bool(bool),
}

impl ExprValue {
    /// Convert this value to `f64`, parsing numeric strings and mapping booleans to `0.0`/`1.0`.
    pub fn as_num(&self) -> Result<f64> {
        match self {
            ExprValue::Num(n) => Ok(*n),
            ExprValue::Bool(b) => Ok(if *b { 1.0 } else { 0.0 }),
            ExprValue::Str(s) => s
                .trim()
                .parse::<f64>()
                .map_err(|_| anyhow!("Cannot convert string {:?} to number", s)),
        }
    }

    /// Evaluate truthiness: non-zero non-NaN numbers, non-empty strings, or `true`.
    pub fn as_bool(&self) -> bool {
        match self {
            ExprValue::Bool(b) => *b,
            ExprValue::Num(n) => *n != 0.0 && !n.is_nan(),
            ExprValue::Str(s) => !s.is_empty(),
        }
    }

    /// Render this value as a clean human-readable string suitable for text templates.
    pub fn to_display_string(&self) -> String {
        match self {
            ExprValue::Str(s) => s.clone(),
            ExprValue::Bool(b) => {
                if *b {
                    "true".to_string()
                } else {
                    "false".to_string()
                }
            }
            ExprValue::Num(n) => format_number(*n),
        }
    }
}

impl fmt::Display for ExprValue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.to_display_string())
    }
}

impl From<f64> for ExprValue {
    fn from(v: f64) -> Self {
        ExprValue::Num(v)
    }
}

impl From<f32> for ExprValue {
    fn from(v: f32) -> Self {
        ExprValue::Num(v as f64)
    }
}

impl From<i64> for ExprValue {
    fn from(v: i64) -> Self {
        ExprValue::Num(v as f64)
    }
}

impl From<i32> for ExprValue {
    fn from(v: i32) -> Self {
        ExprValue::Num(v as f64)
    }
}

impl From<u32> for ExprValue {
    fn from(v: u32) -> Self {
        ExprValue::Num(v as f64)
    }
}

impl From<usize> for ExprValue {
    fn from(v: usize) -> Self {
        ExprValue::Num(v as f64)
    }
}

impl From<bool> for ExprValue {
    fn from(v: bool) -> Self {
        ExprValue::Bool(v)
    }
}

impl From<String> for ExprValue {
    fn from(v: String) -> Self {
        ExprValue::Str(v)
    }
}

impl From<&str> for ExprValue {
    fn from(v: &str) -> Self {
        ExprValue::Str(v.to_string())
    }
}

/// Evaluation environment providing timeline state and custom user variables.
#[derive(Debug, Clone, PartialEq)]
pub struct ExprEnv {
    /// Current frame index (0-based).
    pub frame: f64,
    /// Frames per second (e.g., `30.0`, `60.0`).
    pub fps: f64,
    /// Elapsed timeline time in seconds (`frame / fps`).
    pub t: f64,
    /// Total scene duration in seconds (`duration_frames / fps`).
    pub duration: f64,
    /// Normalized scene progress in `[0.0, 1.0]`.
    pub progress: f64,
    /// Custom named variables accessible inside expressions and templates.
    pub vars: HashMap<String, ExprValue>,
}

impl Default for ExprEnv {
    fn default() -> Self {
        Self::new(0.0, 30.0, 30.0)
    }
}

impl ExprEnv {
    /// Construct an [`ExprEnv`] from `(frame, fps, duration_frames)`.
    ///
    /// Computes `t = frame / fps`, `duration = duration_frames / fps`, and
    /// `progress = (frame / duration_frames).clamp(0.0, 1.0)`.
    pub fn new(frame: f64, fps: f64, duration_frames: f64) -> Self {
        let safe_fps = if fps > 0.0 { fps } else { 30.0 };
        let t = frame / safe_fps;
        let safe_dur_frames = duration_frames.max(0.0);
        let duration = safe_dur_frames / safe_fps;
        let progress = if safe_dur_frames > 0.0 {
            (frame / safe_dur_frames).clamp(0.0, 1.0)
        } else {
            0.0
        };
        Self {
            frame,
            fps: safe_fps,
            t,
            duration,
            progress,
            vars: HashMap::new(),
        }
    }

    /// Builder-style helper to insert a custom variable.
    pub fn with_var(mut self, name: impl Into<String>, value: impl Into<ExprValue>) -> Self {
        self.vars.insert(name.into(), value.into());
        self
    }

    /// Mutably insert or overwrite a custom variable.
    pub fn set_var(&mut self, name: impl Into<String>, value: impl Into<ExprValue>) {
        self.vars.insert(name.into(), value.into());
    }

    /// Resolve a variable name against custom `vars`, timeline fields, and math constants.
    pub fn resolve(&self, name: &str) -> Option<ExprValue> {
        if let Some(v) = self.vars.get(name) {
            return Some(v.clone());
        }
        match name {
            "frame" => Some(ExprValue::Num(self.frame)),
            "fps" => Some(ExprValue::Num(self.fps)),
            "t" => Some(ExprValue::Num(self.t)),
            "duration" => Some(ExprValue::Num(self.duration)),
            "duration_frames" => Some(ExprValue::Num(self.duration * self.fps)),
            "progress" => Some(ExprValue::Num(self.progress)),
            "PI" | "pi" => Some(ExprValue::Num(std::f64::consts::PI)),
            "TAU" | "tau" => Some(ExprValue::Num(std::f64::consts::TAU)),
            _ => None,
        }
    }
}

/// Evaluate a reactive expression string against `env`.
pub fn eval_expr(src: &str, env: &ExprEnv) -> Result<ExprValue> {
    let tokens = tokenize(src)?;
    if tokens.len() == 1 && matches!(tokens[0], Token::Eof) {
        bail!("Empty expression");
    }
    let mut parser = Parser::new(&tokens);
    let ast = parser.parse_expr(0)?;
    if !matches!(parser.peek(), Token::Eof) {
        bail!("Unexpected trailing token {:?} in expression {:?}", parser.peek(), src);
    }
    eval_ast(&ast, env)
}

/// Evaluate a text template containing zero or more `{{ expr }}` interpolations.
///
/// Single braces (e.g. raw JSON literals like `{"label":"WIDGET04"}`) pass through untouched.
pub fn eval_template(template: &str, env: &ExprEnv) -> Result<String> {
    if !template.contains("{{") {
        return Ok(template.to_string());
    }

    let bytes = template.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len);
    let mut i = 0usize;

    while i < len {
        if i + 1 < len && bytes[i] == b'{' && bytes[i + 1] == b'{' {
            let expr_start = i + 2;
            let mut j = expr_start;
            let mut in_quote: Option<u8> = None;
            let mut escaped = false;
            let mut found_end = None;

            while j < len {
                let b = bytes[j];
                if let Some(q) = in_quote {
                    if escaped {
                        escaped = false;
                    } else if b == b'\\' {
                        escaped = true;
                    } else if b == q {
                        in_quote = None;
                    }
                    j += 1;
                    continue;
                }

                if b == b'"' || b == b'\'' {
                    in_quote = Some(b);
                    j += 1;
                    continue;
                }

                if j + 1 < len && b == b'}' && bytes[j + 1] == b'}' {
                    found_end = Some(j);
                    break;
                }
                j += 1;
            }

            let Some(expr_end) = found_end else {
                bail!("Unclosed template interpolation '{{{{' in {:?}", template);
            };

            let inner = template[expr_start..expr_end].trim();
            if inner.is_empty() {
                bail!("Empty template interpolation '{{{{}}}}' in {:?}", template);
            }
            let val = eval_expr(inner, env)?;
            out.push_str(&val.to_display_string());
            i = expr_end + 2;
        } else {
            let ch = template[i..].chars().next().unwrap();
            out.push(ch);
            i += ch.len_utf8();
        }
    }

    Ok(out)
}

/// Semantic world palette catalog mapping world tokens (e.g. `"vox.bg"`, `"math.blue"`)
/// to curated hex colors.
const WORLD_THEME_TOKENS: &[(&str, &str)] = &[
    // World 1: Vox Editorial Paper
    ("vox.bg", "#F6F1E7"),
    ("vox.surface", "#FFFDF8"),
    ("vox.ink", "#171B24"),
    ("vox.muted", "#6B6559"),
    ("vox.border", "#D8CEBC"),
    ("vox.dot", "#C9BDA6"),
    ("vox.accent", "#E63946"),
    ("vox.highlight", "#FFE24A"),
    ("vox.forest", "#1B5E4B"),
    ("vox.slate", "#475569"),
    ("vox.ochre", "#D97706"),
    ("vox.navy", "#1D3557"),
    // World 2: 3Blue1Brown / Math Vector Stage
    ("math.bg", "#090E1A"),
    ("math.surface", "#111A2E"),
    ("math.border", "#233452"),
    ("math.grid", "#1E2F4F"),
    ("math.subgrid", "#142038"),
    ("math.ink", "#F8FAFC"),
    ("math.muted", "#94A3B8"),
    ("math.blue", "#38BDF8"),
    ("math.gold", "#FBBF24"),
    ("math.coral", "#FB7185"),
    ("math.mint", "#34D399"),
    ("math.violet", "#A78BFA"),
    ("math.teal", "#2DD4BF"),
    ("math.amber", "#F59E0B"),
    // World 3: Engineering Blueprint
    ("blueprint.bg", "#0A192F"),
    ("blueprint.surface", "#112240"),
    ("blueprint.grid", "#1D3B66"),
    ("blueprint.minor", "#152D52"),
    ("blueprint.ink", "#E6F1FF"),
    ("blueprint.muted", "#8892B0"),
    ("blueprint.cyan", "#00E5FF"),
    ("blueprint.amber", "#FFB300"),
    ("blueprint.coral", "#FF5370"),
    ("blueprint.mint", "#64FFDA"),
    ("blueprint.white", "#F0F7FF"),
    // World 4: Terminal / Systems CLI
    ("term.bg", "#0C1117"),
    ("term.surface", "#161B22"),
    ("term.border", "#30363D"),
    ("term.ink", "#E6EDF3"),
    ("term.muted", "#8B949E"),
    ("term.green", "#3FB950"),
    ("term.amber", "#D29922"),
    ("term.cyan", "#58A6FF"),
    ("term.red", "#F85149"),
    ("term.purple", "#BC8CFF"),
];

/// Map a semantic world color token (with optional leading `@`) straight to a static hex string.
///
/// Examples:
/// - `"vox.bg"` -> `Some("#F6F1E7")`
/// - `"math.blue"` -> `Some("#38BDF8")`
/// - `"blueprint.cyan"` -> `Some("#00E5FF")`
/// - `"term.green"` -> `Some("#3FB950")`
pub fn resolve_theme_color(token: &str) -> Option<&'static str> {
    let trimmed = token.trim();
    let stripped = trimmed.strip_prefix('@').unwrap_or(trimmed);
    let lower = stripped.to_ascii_lowercase();
    for &(key, hex) in WORLD_THEME_TOKENS {
        if key == lower {
            return Some(hex);
        }
    }
    None
}

/// Resolve a theme token if recognized, otherwise return the original color string unchanged.
pub fn resolve_color_or_passthrough(color: &str) -> &str {
    resolve_theme_color(color).unwrap_or(color)
}

/// Return the full static catalog of `(token, hex)` world theme definitions.
pub fn theme_tokens() -> &'static [(&'static str, &'static str)] {
    WORLD_THEME_TOKENS
}

// ---------------------------------------------------------------------------
// Lexer
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Num(f64),
    Str(String),
    Bool(bool),
    Ident(String),
    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Bang,
    EqEq,
    NotEq,
    Lt,
    LtEq,
    Gt,
    GtEq,
    AndAnd,
    OrOr,
    Question,
    Colon,
    LParen,
    RParen,
    Comma,
    Eof,
}

fn tokenize(src: &str) -> Result<Vec<Token>> {
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut i = 0usize;
    let mut tokens = Vec::new();

    while i < len {
        let b = bytes[i];
        if b.is_ascii_whitespace() {
            i += 1;
            continue;
        }

        // String literal (single or double quoted)
        if b == b'"' || b == b'\'' {
            let quote = b;
            i += 1;
            let mut s = String::new();
            let mut closed = false;
            while i < len {
                let ch_byte = bytes[i];
                if ch_byte == b'\\' {
                    i += 1;
                    if i >= len {
                        bail!("Unterminated escape sequence in string literal");
                    }
                    let esc = bytes[i];
                    match esc {
                        b'n' => s.push('\n'),
                        b'r' => s.push('\r'),
                        b't' => s.push('\t'),
                        b'\\' => s.push('\\'),
                        b'"' => s.push('"'),
                        b'\'' => s.push('\''),
                        other => {
                            s.push('\\');
                            s.push(other as char);
                        }
                    }
                    i += 1;
                } else if ch_byte == quote {
                    i += 1;
                    closed = true;
                    break;
                } else {
                    let ch = src[i..].chars().next().unwrap();
                    s.push(ch);
                    i += ch.len_utf8();
                }
            }
            if !closed {
                bail!("Unterminated string literal in expression {:?}", src);
            }
            tokens.push(Token::Str(s));
            continue;
        }

        // Number literal (hex `0x...`, decimal, or `.5`)
        if b.is_ascii_digit() || (b == b'.' && i + 1 < len && bytes[i + 1].is_ascii_digit()) {
            if b == b'0' && i + 1 < len && (bytes[i + 1] == b'x' || bytes[i + 1] == b'X') {
                i += 2;
                let hex_start = i;
                while i < len && bytes[i].is_ascii_hexdigit() {
                    i += 1;
                }
                if i == hex_start {
                    bail!("Invalid hexadecimal literal in expression {:?}", src);
                }
                let val = u64::from_str_radix(&src[hex_start..i], 16)
                    .map_err(|e| anyhow!("Hex literal overflow: {e}"))?;
                tokens.push(Token::Num(val as f64));
                continue;
            }

            let start = i;
            while i < len && bytes[i].is_ascii_digit() {
                i += 1;
            }
            if i < len && bytes[i] == b'.' {
                i += 1;
                while i < len && bytes[i].is_ascii_digit() {
                    i += 1;
                }
            }
            if i < len && (bytes[i] == b'e' || bytes[i] == b'E') {
                let exp_mark = i;
                i += 1;
                if i < len && (bytes[i] == b'+' || bytes[i] == b'-') {
                    i += 1;
                }
                let exp_digits_start = i;
                while i < len && bytes[i].is_ascii_digit() {
                    i += 1;
                }
                if i == exp_digits_start {
                    i = exp_mark;
                }
            }
            let num_str = &src[start..i];
            let val = num_str
                .parse::<f64>()
                .map_err(|_| anyhow!("Invalid number literal {:?}", num_str))?;
            tokens.push(Token::Num(val));
            continue;
        }

        // Identifier or boolean keyword (allows dotted namespaced vars like `node.x`)
        if b.is_ascii_alphabetic() || b == b'_' {
            let start = i;
            i += 1;
            while i < len {
                let c = bytes[i];
                if c.is_ascii_alphanumeric() || c == b'_' {
                    i += 1;
                } else if c == b'.'
                    && i + 1 < len
                    && (bytes[i + 1].is_ascii_alphabetic() || bytes[i + 1] == b'_')
                {
                    i += 1;
                } else {
                    break;
                }
            }
            let ident = &src[start..i];
            match ident {
                "true" => tokens.push(Token::Bool(true)),
                "false" => tokens.push(Token::Bool(false)),
                _ => tokens.push(Token::Ident(ident.to_string())),
            }
            continue;
        }

        // Two-character operators
        if i + 1 < len {
            let pair = (b, bytes[i + 1]);
            let two_tok = match pair {
                (b'=', b'=') => Some(Token::EqEq),
                (b'!', b'=') => Some(Token::NotEq),
                (b'<', b'=') => Some(Token::LtEq),
                (b'>', b'=') => Some(Token::GtEq),
                (b'&', b'&') => Some(Token::AndAnd),
                (b'|', b'|') => Some(Token::OrOr),
                _ => None,
            };
            if let Some(tok) = two_tok {
                tokens.push(tok);
                i += 2;
                continue;
            }
        }

        // Single-character operators and punctuation
        let one_tok = match b {
            b'+' => Token::Plus,
            b'-' => Token::Minus,
            b'*' => Token::Star,
            b'/' => Token::Slash,
            b'%' => Token::Percent,
            b'!' => Token::Bang,
            b'<' => Token::Lt,
            b'>' => Token::Gt,
            b'?' => Token::Question,
            b':' => Token::Colon,
            b'(' => Token::LParen,
            b')' => Token::RParen,
            b',' => Token::Comma,
            _ => bail!("Unexpected character {:?} at byte {} in {:?}", b as char, i, src),
        };
        tokens.push(one_tok);
        i += 1;
    }

    tokens.push(Token::Eof);
    Ok(tokens)
}

// ---------------------------------------------------------------------------
// AST & Recursive-Descent Parser
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
enum Expr {
    Lit(ExprValue),
    Var(String),
    Unary {
        op: UnaryOp,
        rhs: Box<Expr>,
    },
    Binary {
        op: BinaryOp,
        lhs: Box<Expr>,
        rhs: Box<Expr>,
    },
    Ternary {
        cond: Box<Expr>,
        then_branch: Box<Expr>,
        else_branch: Box<Expr>,
    },
    Call {
        name: String,
        args: Vec<Expr>,
    },
}

#[derive(Debug, Clone, Copy)]
enum UnaryOp {
    Neg,
    Not,
    Pos,
}

#[derive(Debug, Clone, Copy)]
enum BinaryOp {
    Add,
    Sub,
    Mul,
    Div,
    Rem,
    Eq,
    NotEq,
    Lt,
    LtEq,
    Gt,
    GtEq,
    And,
    Or,
}

struct Parser<'a> {
    tokens: &'a [Token],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn new(tokens: &'a [Token]) -> Self {
        Self { tokens, pos: 0 }
    }

    fn peek(&self) -> &Token {
        self.tokens.get(self.pos).unwrap_or(&Token::Eof)
    }

    fn advance(&mut self) -> &Token {
        let idx = self.pos;
        if self.pos + 1 < self.tokens.len() {
            self.pos += 1;
        }
        self.tokens.get(idx).unwrap_or(&Token::Eof)
    }

    fn parse_expr(&mut self, depth: usize) -> Result<Expr> {
        if depth > MAX_PARSE_DEPTH {
            bail!("Expression exceeds maximum nesting depth ({MAX_PARSE_DEPTH})");
        }
        self.parse_ternary(depth)
    }

    fn parse_ternary(&mut self, depth: usize) -> Result<Expr> {
        let cond = self.parse_or(depth)?;
        if matches!(self.peek(), Token::Question) {
            self.advance();
            let then_branch = self.parse_expr(depth + 1)?;
            if !matches!(self.peek(), Token::Colon) {
                bail!("Expected ':' in ternary expression, found {:?}", self.peek());
            }
            self.advance();
            let else_branch = self.parse_expr(depth + 1)?;
            return Ok(Expr::Ternary {
                cond: Box::new(cond),
                then_branch: Box::new(then_branch),
                else_branch: Box::new(else_branch),
            });
        }
        Ok(cond)
    }

    fn parse_or(&mut self, depth: usize) -> Result<Expr> {
        let mut lhs = self.parse_and(depth)?;
        while matches!(self.peek(), Token::OrOr) {
            self.advance();
            let rhs = self.parse_and(depth)?;
            lhs = Expr::Binary {
                op: BinaryOp::Or,
                lhs: Box::new(lhs),
                rhs: Box::new(rhs),
            };
        }
        Ok(lhs)
    }

    fn parse_and(&mut self, depth: usize) -> Result<Expr> {
        let mut lhs = self.parse_equality(depth)?;
        while matches!(self.peek(), Token::AndAnd) {
            self.advance();
            let rhs = self.parse_equality(depth)?;
            lhs = Expr::Binary {
                op: BinaryOp::And,
                lhs: Box::new(lhs),
                rhs: Box::new(rhs),
            };
        }
        Ok(lhs)
    }

    fn parse_equality(&mut self, depth: usize) -> Result<Expr> {
        let mut lhs = self.parse_comparison(depth)?;
        loop {
            let op = match self.peek() {
                Token::EqEq => BinaryOp::Eq,
                Token::NotEq => BinaryOp::NotEq,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_comparison(depth)?;
            lhs = Expr::Binary {
                op,
                lhs: Box::new(lhs),
                rhs: Box::new(rhs),
            };
        }
        Ok(lhs)
    }

    fn parse_comparison(&mut self, depth: usize) -> Result<Expr> {
        let mut lhs = self.parse_additive(depth)?;
        loop {
            let op = match self.peek() {
                Token::Lt => BinaryOp::Lt,
                Token::LtEq => BinaryOp::LtEq,
                Token::Gt => BinaryOp::Gt,
                Token::GtEq => BinaryOp::GtEq,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_additive(depth)?;
            lhs = Expr::Binary {
                op,
                lhs: Box::new(lhs),
                rhs: Box::new(rhs),
            };
        }
        Ok(lhs)
    }

    fn parse_additive(&mut self, depth: usize) -> Result<Expr> {
        let mut lhs = self.parse_multiplicative(depth)?;
        loop {
            let op = match self.peek() {
                Token::Plus => BinaryOp::Add,
                Token::Minus => BinaryOp::Sub,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_multiplicative(depth)?;
            lhs = Expr::Binary {
                op,
                lhs: Box::new(lhs),
                rhs: Box::new(rhs),
            };
        }
        Ok(lhs)
    }

    fn parse_multiplicative(&mut self, depth: usize) -> Result<Expr> {
        let mut lhs = self.parse_unary(depth)?;
        loop {
            let op = match self.peek() {
                Token::Star => BinaryOp::Mul,
                Token::Slash => BinaryOp::Div,
                Token::Percent => BinaryOp::Rem,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_unary(depth)?;
            lhs = Expr::Binary {
                op,
                lhs: Box::new(lhs),
                rhs: Box::new(rhs),
            };
        }
        Ok(lhs)
    }

    fn parse_unary(&mut self, depth: usize) -> Result<Expr> {
        if depth > MAX_PARSE_DEPTH {
            bail!("Expression exceeds maximum nesting depth ({MAX_PARSE_DEPTH})");
        }
        match self.peek() {
            Token::Minus => {
                self.advance();
                let rhs = self.parse_unary(depth + 1)?;
                Ok(Expr::Unary {
                    op: UnaryOp::Neg,
                    rhs: Box::new(rhs),
                })
            }
            Token::Bang => {
                self.advance();
                let rhs = self.parse_unary(depth + 1)?;
                Ok(Expr::Unary {
                    op: UnaryOp::Not,
                    rhs: Box::new(rhs),
                })
            }
            Token::Plus => {
                self.advance();
                let rhs = self.parse_unary(depth + 1)?;
                Ok(Expr::Unary {
                    op: UnaryOp::Pos,
                    rhs: Box::new(rhs),
                })
            }
            _ => self.parse_primary(depth),
        }
    }

    fn parse_primary(&mut self, depth: usize) -> Result<Expr> {
        match self.advance().clone() {
            Token::Num(n) => Ok(Expr::Lit(ExprValue::Num(n))),
            Token::Str(s) => Ok(Expr::Lit(ExprValue::Str(s))),
            Token::Bool(b) => Ok(Expr::Lit(ExprValue::Bool(b))),
            Token::Ident(name) => {
                if matches!(self.peek(), Token::LParen) {
                    self.advance(); // consume '('
                    let mut args = Vec::new();
                    if !matches!(self.peek(), Token::RParen) {
                        loop {
                            args.push(self.parse_expr(depth + 1)?);
                            if matches!(self.peek(), Token::Comma) {
                                self.advance();
                                continue;
                            }
                            break;
                        }
                    }
                    if !matches!(self.peek(), Token::RParen) {
                        bail!(
                            "Expected ')' after arguments to {name}(), found {:?}",
                            self.peek()
                        );
                    }
                    self.advance(); // consume ')'
                    Ok(Expr::Call { name, args })
                } else {
                    Ok(Expr::Var(name))
                }
            }
            Token::LParen => {
                let inner = self.parse_expr(depth + 1)?;
                if !matches!(self.peek(), Token::RParen) {
                    bail!("Expected closing ')', found {:?}", self.peek());
                }
                self.advance();
                Ok(inner)
            }
            other => bail!("Unexpected token {:?} in expression", other),
        }
    }
}

// ---------------------------------------------------------------------------
// Evaluator & Builtins
// ---------------------------------------------------------------------------

fn eval_ast(expr: &Expr, env: &ExprEnv) -> Result<ExprValue> {
    match expr {
        Expr::Lit(v) => Ok(v.clone()),
        Expr::Var(name) => env
            .resolve(name)
            .ok_or_else(|| anyhow!("Unknown variable {:?}", name)),
        Expr::Unary { op, rhs } => {
            let v = eval_ast(rhs, env)?;
            match op {
                UnaryOp::Neg => Ok(ExprValue::Num(-v.as_num()?)),
                UnaryOp::Pos => Ok(ExprValue::Num(v.as_num()?)),
                UnaryOp::Not => Ok(ExprValue::Bool(!v.as_bool())),
            }
        }
        Expr::Ternary {
            cond,
            then_branch,
            else_branch,
        } => {
            if eval_ast(cond, env)?.as_bool() {
                eval_ast(then_branch, env)
            } else {
                eval_ast(else_branch, env)
            }
        }
        Expr::Binary { op, lhs, rhs } => eval_binary(*op, lhs, rhs, env),
        Expr::Call { name, args } => eval_call(name, args, env),
    }
}

fn eval_binary(op: BinaryOp, lhs: &Expr, rhs: &Expr, env: &ExprEnv) -> Result<ExprValue> {
    // Short-circuit boolean operators
    match op {
        BinaryOp::And => {
            let l = eval_ast(lhs, env)?.as_bool();
            if !l {
                return Ok(ExprValue::Bool(false));
            }
            let r = eval_ast(rhs, env)?.as_bool();
            return Ok(ExprValue::Bool(r));
        }
        BinaryOp::Or => {
            let l = eval_ast(lhs, env)?.as_bool();
            if l {
                return Ok(ExprValue::Bool(true));
            }
            let r = eval_ast(rhs, env)?.as_bool();
            return Ok(ExprValue::Bool(r));
        }
        _ => {}
    }

    let lv = eval_ast(lhs, env)?;
    let rv = eval_ast(rhs, env)?;

    match op {
        BinaryOp::Add => match (&lv, &rv) {
            (ExprValue::Str(_), _) | (_, ExprValue::Str(_)) => Ok(ExprValue::Str(format!(
                "{}{}",
                lv.to_display_string(),
                rv.to_display_string()
            ))),
            _ => Ok(ExprValue::Num(lv.as_num()? + rv.as_num()?)),
        },
        BinaryOp::Sub => Ok(ExprValue::Num(lv.as_num()? - rv.as_num()?)),
        BinaryOp::Mul => Ok(ExprValue::Num(lv.as_num()? * rv.as_num()?)),
        BinaryOp::Div => {
            let denom = rv.as_num()?;
            if denom == 0.0 {
                bail!("Division by zero");
            }
            Ok(ExprValue::Num(lv.as_num()? / denom))
        }
        BinaryOp::Rem => {
            let denom = rv.as_num()?;
            if denom == 0.0 {
                bail!("Modulo by zero");
            }
            Ok(ExprValue::Num(lv.as_num()? % denom))
        }
        BinaryOp::Eq => Ok(ExprValue::Bool(values_equal(&lv, &rv))),
        BinaryOp::NotEq => Ok(ExprValue::Bool(!values_equal(&lv, &rv))),
        BinaryOp::Lt => compare_values(&lv, &rv, |o| o.is_lt()),
        BinaryOp::LtEq => compare_values(&lv, &rv, |o| o.is_le()),
        BinaryOp::Gt => compare_values(&lv, &rv, |o| o.is_gt()),
        BinaryOp::GtEq => compare_values(&lv, &rv, |o| o.is_ge()),
        BinaryOp::And | BinaryOp::Or => unreachable!(),
    }
}

fn values_equal(a: &ExprValue, b: &ExprValue) -> bool {
    match (a, b) {
        (ExprValue::Num(x), ExprValue::Num(y)) => x == y,
        (ExprValue::Str(x), ExprValue::Str(y)) => x == y,
        (ExprValue::Bool(x), ExprValue::Bool(y)) => x == y,
        _ => false,
    }
}

fn compare_values(
    a: &ExprValue,
    b: &ExprValue,
    pred: impl FnOnce(std::cmp::Ordering) -> bool,
) -> Result<ExprValue> {
    let ord = match (a, b) {
        (ExprValue::Str(x), ExprValue::Str(y)) => x.cmp(y),
        _ => {
            let x = a.as_num()?;
            let y = b.as_num()?;
            let Some(o) = x.partial_cmp(&y) else {
                return Ok(ExprValue::Bool(false));
            };
            o
        }
    };
    Ok(ExprValue::Bool(pred(ord)))
}

fn eval_call(name: &str, raw_args: &[Expr], env: &ExprEnv) -> Result<ExprValue> {
    // Lazy short-circuiting conditional builtin
    if name == "if" {
        if raw_args.len() != 3 {
            bail!("if(cond, a, b) expects 3 arguments, got {}", raw_args.len());
        }
        return if eval_ast(&raw_args[0], env)?.as_bool() {
            eval_ast(&raw_args[1], env)
        } else {
            eval_ast(&raw_args[2], env)
        };
    }

    let mut args = Vec::with_capacity(raw_args.len());
    for a in raw_args {
        args.push(eval_ast(a, env)?);
    }

    let expect_arity = |expected: usize| -> Result<()> {
        if args.len() != expected {
            bail!("{name}() expects {expected} argument(s), got {}", args.len());
        }
        Ok(())
    };

    match name {
        "min" => {
            if args.is_empty() {
                bail!("min() expects at least 1 argument");
            }
            let mut acc = args[0].as_num()?;
            for v in &args[1..] {
                acc = acc.min(v.as_num()?);
            }
            Ok(ExprValue::Num(acc))
        }
        "max" => {
            if args.is_empty() {
                bail!("max() expects at least 1 argument");
            }
            let mut acc = args[0].as_num()?;
            for v in &args[1..] {
                acc = acc.max(v.as_num()?);
            }
            Ok(ExprValue::Num(acc))
        }
        "abs" => {
            expect_arity(1)?;
            Ok(ExprValue::Num(args[0].as_num()?.abs()))
        }
        "round" => match args.len() {
            1 => Ok(ExprValue::Num(args[0].as_num()?.round())),
            2 => {
                let x = args[0].as_num()?;
                let decimals = args[1].as_num()?.clamp(0.0, 12.0) as i32;
                let factor = 10_f64.powi(decimals);
                Ok(ExprValue::Num((x * factor).round() / factor))
            }
            n => bail!("round() expects 1 or 2 arguments, got {n}"),
        },
        "floor" => {
            expect_arity(1)?;
            Ok(ExprValue::Num(args[0].as_num()?.floor()))
        }
        "ceil" => {
            expect_arity(1)?;
            Ok(ExprValue::Num(args[0].as_num()?.ceil()))
        }
        "clamp" => {
            expect_arity(3)?;
            let x = args[0].as_num()?;
            let a = args[1].as_num()?;
            let b = args[2].as_num()?;
            let (lo, hi) = if a <= b { (a, b) } else { (b, a) };
            Ok(ExprValue::Num(x.clamp(lo, hi)))
        }
        "lerp" => {
            expect_arity(3)?;
            let a = args[0].as_num()?;
            let b = args[1].as_num()?;
            let t = args[2].as_num()?;
            Ok(ExprValue::Num(a + (b - a) * t))
        }
        "smoothstep" => match args.len() {
            1 => {
                let u = args[0].as_num()?.clamp(0.0, 1.0);
                Ok(ExprValue::Num(u * u * (3.0 - 2.0 * u)))
            }
            3 => {
                let edge0 = args[0].as_num()?;
                let edge1 = args[1].as_num()?;
                let x = args[2].as_num()?;
                let span = edge1 - edge0;
                let u = if span.abs() < 1e-12 {
                    if x < edge0 { 0.0 } else { 1.0 }
                } else {
                    ((x - edge0) / span).clamp(0.0, 1.0)
                };
                Ok(ExprValue::Num(u * u * (3.0 - 2.0 * u)))
            }
            n => bail!("smoothstep() expects 1 or 3 arguments, got {n}"),
        },
        "pow" => {
            expect_arity(2)?;
            Ok(ExprValue::Num(args[0].as_num()?.powf(args[1].as_num()?)))
        }
        "sqrt" => {
            expect_arity(1)?;
            let x = args[0].as_num()?;
            if x < -1e-12 {
                bail!("sqrt() domain error: negative input {x}");
            }
            Ok(ExprValue::Num(x.max(0.0).sqrt()))
        }
        "sin" => {
            expect_arity(1)?;
            Ok(ExprValue::Num(args[0].as_num()?.sin()))
        }
        "cos" => {
            expect_arity(1)?;
            Ok(ExprValue::Num(args[0].as_num()?.cos()))
        }
        "len" => {
            expect_arity(1)?;
            let s = args[0].to_display_string();
            Ok(ExprValue::Num(s.chars().count() as f64))
        }
        "upper" => {
            expect_arity(1)?;
            Ok(ExprValue::Str(args[0].to_display_string().to_uppercase()))
        }
        "lower" => {
            expect_arity(1)?;
            Ok(ExprValue::Str(args[0].to_display_string().to_lowercase()))
        }
        "substr" => {
            if args.len() != 2 && args.len() != 3 {
                bail!("substr() expects 2 or 3 arguments, got {}", args.len());
            }
            let s = args[0].to_display_string();
            let chars: Vec<char> = s.chars().collect();
            let start = args[1].as_num()?.max(0.0).floor() as usize;
            if start >= chars.len() {
                return Ok(ExprValue::Str(String::new()));
            }
            let end = if args.len() == 3 {
                let count = args[2].as_num()?.max(0.0).floor() as usize;
                start.saturating_add(count).min(chars.len())
            } else {
                chars.len()
            };
            Ok(ExprValue::Str(chars[start..end].iter().collect()))
        }
        "pad_start" => {
            if args.len() != 2 && args.len() != 3 {
                bail!("pad_start() expects 2 or 3 arguments, got {}", args.len());
            }
            let s = args[0].to_display_string();
            let target_width = args[1].as_num()?.max(0.0).floor() as usize;
            let pad_str = if args.len() == 3 {
                args[2].to_display_string()
            } else {
                " ".to_string()
            };
            let current_len = s.chars().count();
            if current_len >= target_width || pad_str.is_empty() {
                return Ok(ExprValue::Str(s));
            }
            let needed = target_width - current_len;
            let pad_chars: Vec<char> = pad_str.chars().collect();
            let mut out = String::with_capacity(s.len() + needed);
            for k in 0..needed {
                out.push(pad_chars[k % pad_chars.len()]);
            }
            out.push_str(&s);
            Ok(ExprValue::Str(out))
        }
        "hex" => {
            if args.len() != 1 && args.len() != 2 {
                bail!("hex() expects 1 or 2 arguments, got {}", args.len());
            }
            let n = args[0].as_num()?;
            if !n.is_finite() {
                bail!("hex() requires a finite number");
            }
            let width = if args.len() == 2 {
                args[1].as_num()?.max(0.0).floor() as usize
            } else {
                0
            };
            let rounded = n.round();
            let neg = rounded < 0.0;
            let mag = rounded.abs() as u64;
            let body = if width > 0 {
                format!("{:0>width$X}", mag, width = width)
            } else {
                format!("{mag:X}")
            };
            if neg {
                Ok(ExprValue::Str(format!("-{body}")))
            } else {
                Ok(ExprValue::Str(body))
            }
        }
        "comma" => {
            if args.len() != 1 && args.len() != 2 {
                bail!("comma() expects 1 or 2 arguments, got {}", args.len());
            }
            let n = args[0].as_num()?;
            let decimals = if args.len() == 2 {
                Some(args[1].as_num()?.clamp(0.0, 12.0).floor() as usize)
            } else {
                None
            };
            Ok(ExprValue::Str(format_comma(n, decimals)))
        }
        "fmt_bytes" => {
            expect_arity(1)?;
            let n = args[0].as_num()?;
            Ok(ExprValue::Str(format_bytes(n)))
        }
        "theme" => {
            expect_arity(1)?;
            let tok = args[0].to_display_string();
            let hex = resolve_theme_color(&tok)
                .ok_or_else(|| anyhow!("Unknown theme color token {:?}", tok))?;
            Ok(ExprValue::Str(hex.to_string()))
        }
        _ => bail!("Unknown function {:?}()", name),
    }
}

fn format_number(n: f64) -> String {
    if !n.is_finite() {
        return format!("{n}");
    }
    let clean = if n == 0.0 { 0.0 } else { n };
    if clean.abs() < 1e15 && (clean - clean.round()).abs() < 1e-12 {
        format!("{}", clean.round() as i64)
    } else {
        format!("{clean}")
    }
}

fn format_comma(n: f64, decimals: Option<usize>) -> String {
    if !n.is_finite() {
        return format!("{n}");
    }
    let clean = if n == 0.0 { 0.0 } else { n };
    let neg = clean < 0.0;
    let abs = clean.abs();

    let raw = match decimals {
        Some(prec) => format!("{:.prec$}", abs, prec = prec),
        None => format_number(abs),
    };

    let (int_part, frac_part) = match raw.split_once('.') {
        Some((i, f)) => (i, Some(f)),
        None => (raw.as_str(), None),
    };

    let bytes = int_part.as_bytes();
    let mut grouped = String::with_capacity(int_part.len() + int_part.len() / 3 + 2);
    if neg {
        grouped.push('-');
    }
    let len = bytes.len();
    for (idx, &b) in bytes.iter().enumerate() {
        if idx > 0 && (len - idx) % 3 == 0 {
            grouped.push(',');
        }
        grouped.push(b as char);
    }
    if let Some(frac) = frac_part {
        grouped.push('.');
        grouped.push_str(frac);
    }
    grouped
}

fn format_bytes(n: f64) -> String {
    if !n.is_finite() {
        return format!("{n} B");
    }
    let sign = if n < 0.0 { "-" } else { "" };
    let abs = n.abs();
    if abs < 1_000.0 {
        format!("{sign}{} B", abs.round() as u64)
    } else if abs < 1_000_000.0 {
        format!("{sign}{:.1} KB", abs / 1_000.0)
    } else if abs < 1_000_000_000.0 {
        format!("{sign}{:.1} MB", abs / 1_000_000.0)
    } else if abs < 1_000_000_000_000.0 {
        format!("{sign}{:.1} GB", abs / 1_000_000_000.0)
    } else {
        format!("{sign}{:.1} TB", abs / 1_000_000_000_000.0)
    }
}

// ---------------------------------------------------------------------------
// Unit Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    fn approx(val: ExprValue, expected: f64) {
        match val {
            ExprValue::Num(n) => {
                assert!(
                    (n - expected).abs() < 1e-6,
                    "expected {expected}, got {n}"
                );
            }
            other => panic!("expected Num({expected}), got {other:?}"),
        }
    }

    #[test]
    fn arithmetic_precedence_and_unary() {
        let env = ExprEnv::new(45.0, 30.0, 150.0);
        approx(eval_expr("1 + 2 * 3", &env).unwrap(), 7.0);
        approx(eval_expr("(1 + 2) * 3", &env).unwrap(), 9.0);
        approx(eval_expr("-3 + 5 * 2", &env).unwrap(), 7.0);
        approx(eval_expr("--5", &env).unwrap(), 5.0);
        approx(eval_expr("17 % 5", &env).unwrap(), 2.0);
        approx(eval_expr("0x0A + 0x10", &env).unwrap(), 26.0);
        approx(eval_expr("1.5e2 / 3", &env).unwrap(), 50.0);
        assert!(eval_expr("10 / 0", &env).is_err());
        assert!(eval_expr("10 % 0", &env).is_err());
        assert!(eval_expr("1 + 2 3", &env).is_err());
    }

    #[test]
    fn env_variables_and_custom_vars() {
        let env = ExprEnv::new(45.0, 30.0, 150.0)
            .with_var("rows", 120_000)
            .with_var("tag", "WIDGET04")
            .with_var("node.x", 320.5);

        approx(eval_expr("frame", &env).unwrap(), 45.0);
        approx(eval_expr("fps", &env).unwrap(), 30.0);
        approx(eval_expr("t", &env).unwrap(), 1.5);
        approx(eval_expr("duration", &env).unwrap(), 5.0);
        approx(eval_expr("progress", &env).unwrap(), 0.3);
        approx(eval_expr("rows", &env).unwrap(), 120_000.0);
        approx(eval_expr("node.x", &env).unwrap(), 320.5);
        assert_eq!(
            eval_expr("tag", &env).unwrap(),
            ExprValue::Str("WIDGET04".to_string())
        );
    }

    #[test]
    fn logic_comparisons_ternary_and_short_circuit() {
        let env = ExprEnv::new(60.0, 30.0, 120.0);
        assert_eq!(
            eval_expr("frame == 60 && progress >= 0.5 && !(t < 1)", &env).unwrap(),
            ExprValue::Bool(true)
        );
        assert_eq!(
            eval_expr("frame != 60 || progress > 0.25", &env).unwrap(),
            ExprValue::Bool(true)
        );
        // Short-circuit prevents division by zero
        assert_eq!(
            eval_expr("false && (1 / 0 == 0)", &env).unwrap(),
            ExprValue::Bool(false)
        );
        assert_eq!(
            eval_expr("true || (1 / 0 == 0)", &env).unwrap(),
            ExprValue::Bool(true)
        );
        approx(eval_expr("true ? 42 : 1 / 0", &env).unwrap(), 42.0);
        approx(eval_expr("if(false, 1 / 0, 99)", &env).unwrap(), 99.0);
        // Right-associative chained ternary
        approx(eval_expr("false ? 1 : true ? 2 : 3", &env).unwrap(), 2.0);
        assert_eq!(
            eval_expr("'alpha' < 'beta' && 'x' == \"x\"", &env).unwrap(),
            ExprValue::Bool(true)
        );
    }

    #[test]
    fn math_and_string_builtins() {
        let env = ExprEnv::default();
        approx(eval_expr("min(9, 3, 7)", &env).unwrap(), 3.0);
        approx(eval_expr("max(-2, 5, 1)", &env).unwrap(), 5.0);
        approx(eval_expr("abs(-12.5)", &env).unwrap(), 12.5);
        approx(eval_expr("round(3.6)", &env).unwrap(), 4.0);
        approx(eval_expr("round(3.14159, 2)", &env).unwrap(), 3.14);
        approx(eval_expr("floor(3.9)", &env).unwrap(), 3.0);
        approx(eval_expr("ceil(3.1)", &env).unwrap(), 4.0);
        approx(eval_expr("clamp(15, 0, 10)", &env).unwrap(), 10.0);
        approx(eval_expr("lerp(10, 20, 0.25)", &env).unwrap(), 12.5);
        approx(eval_expr("smoothstep(0, 10, 5)", &env).unwrap(), 0.5);
        approx(eval_expr("smoothstep(0, 10, 0)", &env).unwrap(), 0.0);
        approx(eval_expr("smoothstep(0, 10, 10)", &env).unwrap(), 1.0);
        approx(eval_expr("pow(2, 8)", &env).unwrap(), 256.0);
        approx(eval_expr("sqrt(81)", &env).unwrap(), 9.0);
        approx(eval_expr("sin(0) + cos(0)", &env).unwrap(), 1.0);
        approx(eval_expr("len('WIDGET04')", &env).unwrap(), 8.0);
        assert_eq!(
            eval_expr("upper('proto')", &env).unwrap(),
            ExprValue::Str("PROTO".to_string())
        );
        assert_eq!(
            eval_expr("lower('WIRE')", &env).unwrap(),
            ExprValue::Str("wire".to_string())
        );
        assert_eq!(
            eval_expr("substr('WIDGET04', 0, 6)", &env).unwrap(),
            ExprValue::Str("WIDGET".to_string())
        );
        assert_eq!(
            eval_expr("substr('WIDGET04', 6)", &env).unwrap(),
            ExprValue::Str("04".to_string())
        );
        assert_eq!(
            eval_expr("pad_start(7, 3, '0')", &env).unwrap(),
            ExprValue::Str("007".to_string())
        );
    }

    #[test]
    fn formatting_builtins_hex_comma_bytes() {
        let env = ExprEnv::default();
        assert_eq!(
            eval_expr("hex(10, 2)", &env).unwrap(),
            ExprValue::Str("0A".to_string())
        );
        assert_eq!(
            eval_expr("hex(255, 4)", &env).unwrap(),
            ExprValue::Str("00FF".to_string())
        );
        assert_eq!(
            eval_expr("comma(120000)", &env).unwrap(),
            ExprValue::Str("120,000".to_string())
        );
        assert_eq!(
            eval_expr("comma(-1234567)", &env).unwrap(),
            ExprValue::Str("-1,234,567".to_string())
        );
        assert_eq!(
            eval_expr("comma(1234.5, 2)", &env).unwrap(),
            ExprValue::Str("1,234.50".to_string())
        );
        assert_eq!(
            eval_expr("fmt_bytes(140000000)", &env).unwrap(),
            ExprValue::Str("140.0 MB".to_string())
        );
        assert_eq!(
            eval_expr("fmt_bytes(45)", &env).unwrap(),
            ExprValue::Str("45 B".to_string())
        );
        assert_eq!(
            eval_expr("fmt_bytes(2500)", &env).unwrap(),
            ExprValue::Str("2.5 KB".to_string())
        );
        assert_eq!(
            eval_expr("fmt_bytes(3200000000)", &env).unwrap(),
            ExprValue::Str("3.2 GB".to_string())
        );
    }

    #[test]
    fn template_interpolation_and_single_brace_passthrough() {
        let env = ExprEnv::new(30.0, 30.0, 150.0)
            .with_var("tag", 10)
            .with_var("rows", 120_000)
            .with_var("payload", 140_000_000);

        let rendered = eval_template(
            "Tag 0x{{ hex(tag, 2) }} | {{ comma(rows) }} rows | {{ fmt_bytes(payload) }} @ t={{ round(t, 1) }}s",
            &env,
        )
        .unwrap();
        assert_eq!(rendered, "Tag 0x0A | 120,000 rows | 140.0 MB @ t=1s");

        // Single braces (JSON strings) remain untouched
        let json_literal = r#"{"label":"WIDGET04","qty":12}"#;
        assert_eq!(eval_template(json_literal, &env).unwrap(), json_literal);

        // Quoted closing braces inside expression do not terminate prematurely
        assert_eq!(eval_template("val={{ 'a}}b' }}!", &env).unwrap(), "val=a}}b!");

        // Unclosed interpolation returns an error
        assert!(eval_template("broken {{ frame", &env).is_err());
    }

    #[test]
    fn world_theme_color_resolution() {
        assert_eq!(resolve_theme_color("vox.bg"), Some("#F6F1E7"));
        assert_eq!(resolve_theme_color("vox.accent"), Some("#E63946"));
        assert_eq!(resolve_theme_color("vox.highlight"), Some("#FFE24A"));
        assert_eq!(resolve_theme_color("vox.forest"), Some("#1B5E4B"));
        assert_eq!(resolve_theme_color("vox.slate"), Some("#475569"));

        assert_eq!(resolve_theme_color("math.bg"), Some("#090E1A"));
        assert_eq!(resolve_theme_color("math.blue"), Some("#38BDF8"));
        assert_eq!(resolve_theme_color("math.gold"), Some("#FBBF24"));
        assert_eq!(resolve_theme_color("math.coral"), Some("#FB7185"));
        assert_eq!(resolve_theme_color("math.mint"), Some("#34D399"));
        assert_eq!(resolve_theme_color("math.violet"), Some("#A78BFA"));

        assert_eq!(resolve_theme_color("blueprint.bg"), Some("#0A192F"));
        assert_eq!(resolve_theme_color("blueprint.cyan"), Some("#00E5FF"));
        assert_eq!(resolve_theme_color("blueprint.amber"), Some("#FFB300"));

        assert_eq!(resolve_theme_color("term.bg"), Some("#0C1117"));
        assert_eq!(resolve_theme_color("term.green"), Some("#3FB950"));

        // Optional '@' prefix and case insensitivity
        assert_eq!(resolve_theme_color("@VOX.HIGHLIGHT"), Some("#FFE24A"));
        assert_eq!(resolve_theme_color("unknown.token"), None);
        assert_eq!(resolve_color_or_passthrough("#123456"), "#123456");

        // Accessible inside expressions too
        let env = ExprEnv::default();
        assert_eq!(
            eval_expr("theme('math.blue')", &env).unwrap(),
            ExprValue::Str("#38BDF8".to_string())
        );
    }
}
