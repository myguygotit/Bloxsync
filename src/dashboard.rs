const DASHBOARD_HTML_TEMPLATE: &str = include_str!("../assets/dashboard.html");
const LOGO_BASE64: &str = include_str!("../assets/logo-base64.txt");
const LOGO_PNG: &[u8] = include_bytes!("../assets/logo.png");

pub fn get_dashboard_html() -> String {
    let b64 = LOGO_BASE64.trim();
    let logo_src = if b64.is_empty() {
        "/api/logo.png".to_string()
    } else {
        format!("data:image/png;base64,{b64}")
    };
    DASHBOARD_HTML_TEMPLATE.replace("{{LOGO_SRC}}", &logo_src)
}

pub fn get_logo_png() -> &'static [u8] {
    LOGO_PNG
}
