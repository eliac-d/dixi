const MOODS = [
  ['angry', new RegExp('(?<!\\p{L})(?:' + 'idiota|est[uú]pid|mierda|maldit|odio|enojad|furios|cabr[oó]n|basura|in[uú]til|c[aá]llate|carajo|joder|puta|rabia|molest' + ')', 'iu'), /😡|🤬|😤/u],
  ['sad', new RegExp('(?<!\\p{L})(?:' + 'triste|lo siento|lament|llor|deprim|perd[oó]n|desafortunad|soledad|mal d[ií]a' + ')', 'iu'), /😢|😭|😞|🥺/u],
  ['sarcastic', new RegExp('(?<!\\p{L})(?:' + 'claro que s[ií]|obvio|por supuesto|qu[eé] sorpresa|aj[aá]|ya veo|c[oó]mo no|como si|ni modo|sarcas|iron[ií]|seguro que' + ')', 'iu'), /🙄|😏/u],
  ['surprised', new RegExp('(?<!\\p{L})(?:' + 'wow|incre[ií]ble|no puede ser|sorprend|guau|imposible|vaya' + ')', 'iu'), /😮|😲|🤯/u],
  ['happy', new RegExp('(?<!\\p{L})(?:' + 'jaj|jej|haha|gracias|genial|excelente|feliz|me encanta|fant[aá]stic|felicidades|buen[ií]sim|te quiero|qu[eé] bueno|divertid|bienvenid|hola|buenos d[ií]as' + ')', 'iu'), /😂|😄|😊|😁|🥰|😍|🤣/u],
  ['curious', /\?|(?<!\p{L})(?:por qu[eé]|c[oó]mo|cu[aá]l|qui[eé]n|explica)/iu, /🤔|🧐/u]
];
const SYMBOLS = ['◈','◉','◆','◊','⬡','⬢','⌬','◐','◑','⟐','⟁','⧉','⧈','⨀','⨁','⨂','⎔','◒','◓'];
function moodOf(t) {
  for (const [name, words, emoji] of MOODS) if (words.test(t) || emoji.test(t)) return name;
  return null;
}