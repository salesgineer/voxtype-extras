// COSMIC panel applet showing voxtype's active dictation language; click switches it.
use cosmic::app::{self, Core};
use cosmic::iced::{Alignment, Subscription, time};
use cosmic::theme;
use cosmic::widget::{self, Row, container};
use cosmic::{Element, Task};
use std::fs;
use std::path::PathBuf;
use std::process::Command;
use std::time::Duration;

const APP_ID: &str = "io.github.salesgineer.voxtype-lang-applet";

#[derive(Clone, Debug)]
enum Message {
    Refresh,
    Toggle,
}

struct VoxtypeLangApplet {
    core: Core,
    lang: String,
}

fn config_path() -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".config")
        });
    base.join("voxtype/config.toml")
}

/// "EN" for the Cohere engine, else the language set under [whisper].
fn read_lang() -> String {
    let text = fs::read_to_string(config_path()).unwrap_or_default();
    let mut section = "";
    let (mut engine, mut second) = ("", "");
    for line in text.lines().map(str::trim) {
        if line.starts_with('[') {
            section = line;
        } else if let Some((key, value)) = line.split_once('=') {
            let value = value.split('"').nth(1).unwrap_or_default();
            match (section, key.trim()) {
                ("", "engine") => engine = value,
                ("[whisper]", "language") => second = value,
                _ => {}
            }
        }
    }
    match engine {
        "cohere" => "EN".into(),
        "whisper" if !second.is_empty() => second.to_uppercase(),
        _ => "--".into(),
    }
}

impl cosmic::Application for VoxtypeLangApplet {
    type Executor = cosmic::SingleThreadExecutor;
    type Flags = ();
    type Message = Message;
    const APP_ID: &'static str = APP_ID;

    fn core(&self) -> &Core {
        &self.core
    }

    fn core_mut(&mut self) -> &mut Core {
        &mut self.core
    }

    fn init(core: Core, (): Self::Flags) -> (Self, app::Task<Self::Message>) {
        (
            Self {
                core,
                lang: read_lang(),
            },
            Task::none(),
        )
    }

    fn style(&self) -> Option<cosmic::iced::theme::Style> {
        Some(cosmic::applet::style())
    }

    fn subscription(&self) -> Subscription<Self::Message> {
        time::every(Duration::from_millis(400)).map(|_| Message::Refresh)
    }

    fn update(&mut self, message: Self::Message) -> app::Task<Self::Message> {
        match message {
            Message::Refresh => self.lang = read_lang(),
            Message::Toggle => {
                let script = PathBuf::from(std::env::var_os("HOME").unwrap_or_default())
                    .join(".local/bin/voxtype-lang-toggle");
                // waited for on a thread, so no zombie stays behind
                std::thread::spawn(move || Command::new(script).status());
            }
        }
        Task::none()
    }

    fn view(&self) -> Element<'_, Self::Message> {
        let size = self.core.applet.suggested_size(true);
        let (major, minor) = self.core.applet.suggested_padding(true);
        let h_pad = if self.core.applet.is_horizontal() { major } else { minor };
        let icon = widget::icon::from_name("audio-input-microphone-symbolic")
            .symbolic(true)
            .size(size.0)
            .into();
        let label = widget::text::body(self.lang.clone()).size(14);
        let content: Element<Message> = Row::with_children(vec![icon, label.into()])
            .align_y(Alignment::Center)
            .spacing(4)
            .into();
        let button = widget::button::custom(content)
            .padding([0, h_pad])
            .class(theme::Button::AppletIcon)
            .on_press(Message::Toggle);
        self.core.applet.autosize_window(container(button)).into()
    }
}

fn main() -> cosmic::iced::Result {
    cosmic::applet::run::<VoxtypeLangApplet>(())
}