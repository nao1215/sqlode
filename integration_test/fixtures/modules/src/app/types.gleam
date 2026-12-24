/// A transparent alias, used without codec hooks.
pub type PersonId =
  Int

pub opaque type Nickname {
  Nickname(String)
}

pub fn nickname_from_string(value: String) -> Nickname {
  Nickname(value)
}

pub fn nickname_to_string(nickname: Nickname) -> String {
  let Nickname(value) = nickname
  value
}
