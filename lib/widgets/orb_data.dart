const String orbDefaultJson = r'''
{
  "settings": {
    "sleepAfter": 50,
    "angerPerTap": 0.17,
    "angerDecay": 0.14,
    "furyHold": 4,
    "furyRecover": 0.55,
    "idleMin": 1.3,
    "idleSpan": 2.4
  },
  "faces": {
    "neutral": {
      "lid": 0.14,
      "brow": -0.7,
      "ey": 0.016,
      "ly": 0.01,
      "oy": 0.004,
      "bo": 0.35,
      "byl": 0.012,
      "byr": 0.012,
      "bal": -0.12,
      "bar": 0.12
    },
    "talk": {
      "ey": 0.002
    },
    "happy": {
      "smile": 0.9,
      "ew": 0.115,
      "eh": 0.2,
      "ey": 0.01,
      "oy": -0.006,
      "bo": 0.9,
      "byl": -0.03,
      "byr": -0.03,
      "bal": -0.08,
      "bar": 0.08
    },
    "joy": {
      "smile": 1,
      "ew": 0.125,
      "eh": 0.23,
      "ey": 0.006,
      "sx": 1.03,
      "sy": 0.98,
      "tilt": 0.04,
      "oy": -0.01,
      "bo": 1,
      "byl": -0.045,
      "byr": -0.045,
      "bal": -0.12,
      "bar": 0.12
    },
    "laugh": {
      "smile": 1,
      "ew": 0.13,
      "eh": 0.2,
      "ey": 0.015,
      "tilt": -0.06,
      "sx": 1.04,
      "sy": 0.97,
      "oy": -0.012,
      "bo": 1,
      "byl": -0.05,
      "byr": -0.05,
      "bal": -0.14,
      "bar": 0.14
    },
    "love": {
      "heart": 1,
      "eh": 0.2,
      "sp": 0.17,
      "tint": 0.22,
      "sx": 1.02,
      "sy": 1.02,
      "bo": 0.85,
      "byl": -0.035,
      "byr": -0.035,
      "bal": -0.16,
      "bar": 0.16
    },
    "shy": {
      "brow": -0.55,
      "lid": 0.12,
      "smile": 0.35,
      "lx": 0.05,
      "ly": 0.03,
      "tint": 0.35,
      "tilt": 0.05,
      "ew": 0.1,
      "bo": 0.85,
      "byl": -0.01,
      "byr": -0.01,
      "bal": -0.3,
      "bar": 0.3
    },
    "annoyed": {
      "brow": 0.45,
      "lid": 0.2,
      "eh": 0.18,
      "ew": 0.095,
      "ey": 0.01,
      "tint": 0.08,
      "bo": 0.85,
      "byl": 0.012,
      "byr": 0.012,
      "bal": 0.22,
      "bar": -0.22
    },
    "angry": {
      "brow": 1,
      "lid": 0.1,
      "eh": 0.2,
      "ew": 0.1,
      "ey": 0.012,
      "tint": 0.3,
      "sy": 0.98,
      "sp": 0.15,
      "bo": 1,
      "byl": 0.02,
      "byr": 0.02,
      "bal": 0.4,
      "bar": -0.4
    },
    "furious": {
      "brow": 1,
      "lid": 0.22,
      "eh": 0.19,
      "ew": 0.108,
      "ey": 0.016,
      "tint": 0.85,
      "sx": 1.05,
      "sy": 0.95,
      "sp": 0.145,
      "sh": 0.45,
      "bo": 1,
      "byl": 0.03,
      "byr": 0.03,
      "bal": 0.52,
      "bar": -0.52
    },
    "sad": {
      "brow": -1,
      "lid": 0.08,
      "eh": 0.19,
      "ey": 0.022,
      "ly": 0.012,
      "oy": 0.01,
      "tilt": -0.03,
      "bo": 1,
      "byl": 0,
      "byr": 0,
      "bal": -0.4,
      "bar": 0.4,
      "tear": 1
    },
    "worried": {
      "brow": -0.7,
      "eh": 0.23,
      "ew": 0.1,
      "ey": 0.005,
      "sp": 0.15,
      "tilt": 0.04,
      "bo": 1,
      "byl": -0.02,
      "byr": -0.02,
      "bal": -0.32,
      "bar": 0.32
    },
    "scared": {
      "ew": 0.1,
      "eh": 0.27,
      "sp": 0.146,
      "ey": -0.008,
      "brow": -0.6,
      "sx": 0.98,
      "sy": 1.03,
      "sh": 0.45,
      "bo": 1,
      "byl": -0.04,
      "byr": -0.04,
      "bal": -0.26,
      "bar": 0.26
    },
    "surprised": {
      "ew": 0.115,
      "eh": 0.27,
      "sp": 0.15,
      "ey": -0.008,
      "sx": 0.98,
      "sy": 1.04,
      "oy": -0.01,
      "bo": 1,
      "byl": -0.06,
      "byr": -0.06
    },
    "think": {
      "lx": -0.06,
      "ly": -0.05,
      "lid": 0.12,
      "brow": -0.15,
      "tilt": 0.05,
      "bo": 0.9,
      "byl": -0.04,
      "byr": 0.01,
      "bal": -0.1,
      "bar": 0.14
    },
    "curious": {
      "lx": 0.05,
      "ly": -0.03,
      "eh": 0.23,
      "tilt": -0.08,
      "brow": -0.1,
      "bo": 0.95,
      "byl": 0.01,
      "byr": -0.06,
      "bal": -0.05,
      "bar": 0.14
    },
    "confused": {
      "cl": 0.75,
      "brow": 0.25,
      "tilt": 0.09,
      "lx": -0.03,
      "eh": 0.21,
      "bo": 0.9,
      "byl": -0.045,
      "byr": 0.015,
      "bal": -0.2,
      "bar": -0.1
    },
    "smug": {
      "lid": 0.35,
      "brow": 0.25,
      "tilt": 0.06,
      "lx": 0.03,
      "bo": 0.9,
      "byl": -0.01,
      "byr": 0.015,
      "bal": -0.05,
      "bar": -0.18
    },
    "sarcastic": {
      "lid": 0.4,
      "brow": 0.3,
      "tilt": 0.07,
      "lx": 0.05,
      "cr": 0.82,
      "ey": 0.01,
      "bo": 0.9,
      "byl": -0.06,
      "byr": 0.012,
      "bal": -0.12,
      "bar": -0.14
    },
    "wink": {
      "cr": 0.06,
      "tilt": 0.06,
      "ew": 0.1,
      "ey": 0.004,
      "bo": 0.85,
      "byl": -0.04,
      "byr": 0.02,
      "bal": -0.1,
      "bar": -0.1
    },
    "look_left": {
      "lx": -0.075
    },
    "look_right": {
      "lx": 0.075
    },
    "look_up": {
      "ly": -0.05,
      "ey": -0.006
    },
    "look_down": {
      "ly": 0.04
    },
    "hum": {
      "smile": 0.55,
      "tilt": 0.06,
      "ew": 0.1,
      "ey": 0.006,
      "bo": 0.6,
      "byl": -0.02,
      "byr": -0.02,
      "bal": -0.08,
      "bar": 0.08
    },
    "drowsy": {
      "lid": 0.52,
      "eh": 0.2,
      "ey": 0.016,
      "tilt": 0.025,
      "oy": 0.006,
      "bo": 0.55,
      "byl": 0.02,
      "byr": 0.02,
      "bal": -0.12,
      "bar": 0.12
    },
    "sleepy": {
      "ew": 0.11,
      "eh": 0.05,
      "ey": 0.024,
      "tilt": 0.02,
      "oy": 0.008,
      "bo": 0.6,
      "byl": 0.025,
      "byr": 0.025,
      "bal": -0.14,
      "bar": 0.14
    },
    "sleep": {
      "ew": 0.115,
      "eh": 0.024,
      "ey": 0.022,
      "tilt": 0.035,
      "oy": 0.012,
      "zz": 1,
      "sy": 0.985
    }
  },
  "rules": [
    {
      "words": [
        "idiota",
        "estupid",
        "mierda",
        "maldit",
        "odio",
        "enojad",
        "furios",
        "cabron",
        "basura",
        "inutil",
        "callate",
        "carajo",
        "joder",
        "puta",
        "rabia",
        "molest",
        "😡",
        "🤬",
        "😤"
      ],
      "chain": [
        {
          "e": "annoyed",
          "ms": 600
        },
        {
          "e": "angry",
          "ms": 1400
        }
      ]
    },
    {
      "words": [
        "triste",
        "lo siento",
        "lament",
        "llor",
        "deprim",
        "perdon",
        "desafortunad",
        "soledad",
        "mal dia",
        "😢",
        "😭",
        "😞",
        "🥺"
      ],
      "chain": [
        {
          "e": "sad",
          "ms": 1800
        }
      ]
    },
    {
      "words": [
        "asust",
        "miedo",
        "terror",
        "socorro",
        "peligro",
        "nervios",
        "panico",
        "susto",
        "😨",
        "😱",
        "😰",
        "😧"
      ],
      "chain": [
        {
          "e": "scared",
          "ms": 1600
        }
      ]
    },
    {
      "words": [
        "claro que si",
        "obvio",
        "por supuesto",
        "que sorpresa",
        "aja",
        "ya veo",
        "como no",
        "como si",
        "ni modo",
        "sarcas",
        "ironi",
        "seguro que",
        "🙄",
        "😏"
      ],
      "chain": [
        {
          "e": "sarcastic",
          "ms": 1900
        }
      ]
    },
    {
      "words": [
        "wow",
        "increible",
        "no puede ser",
        "sorprend",
        "guau",
        "imposible",
        "vaya",
        "😮",
        "😲",
        "🤯"
      ],
      "chain": [
        {
          "e": "surprised",
          "ms": 900
        },
        {
          "e": "happy",
          "ms": 700
        }
      ]
    },
    {
      "words": [
        "te amo",
        "te quiero",
        "amor",
        "carino",
        "enamorad",
        "beso",
        "besi",
        "corazon",
        "te adoro",
        "mi vida",
        "😍",
        "🥰",
        "😘",
        "😻",
        "❤",
        "💕",
        "💖",
        "💗"
      ],
      "chain": [
        {
          "e": "love",
          "ms": 1800
        }
      ]
    },
    {
      "words": [
        "jaj",
        "jej",
        "haha",
        "lol",
        "xd",
        "risa",
        "gracios",
        "😂",
        "🤣",
        "😆"
      ],
      "chain": [
        {
          "e": "laugh",
          "ms": 1000
        },
        {
          "e": "joy",
          "ms": 500
        }
      ]
    },
    {
      "words": [
        "guino",
        "picaron",
        "😉",
        "😜"
      ],
      "chain": [
        {
          "e": "wink",
          "ms": 1100
        }
      ]
    },
    {
      "words": [
        "sueno",
        "cansad",
        "dormir",
        "buenas noches",
        "zzz",
        "bostez",
        "😴",
        "🥱"
      ],
      "chain": [
        {
          "e": "sleepy",
          "ms": 1800
        }
      ]
    },
    {
      "words": [
        "gracias",
        "genial",
        "excelente",
        "feliz",
        "me encanta",
        "fantastic",
        "felicidades",
        "buenisim",
        "que bueno",
        "divertid",
        "bienvenid",
        "hola",
        "buenos dias",
        "😄",
        "😊",
        "😁",
        "🙂"
      ],
      "chain": [
        {
          "e": "happy",
          "ms": 1500
        }
      ]
    },
    {
      "words": [
        "?",
        "por que",
        "como",
        "cual",
        "quien",
        "explica",
        "🤔",
        "🧐"
      ],
      "chain": [
        {
          "e": "curious",
          "ms": 1500
        }
      ]
    },
    {
      "words": [
        "pensar",
        "pienso",
        "analiz",
        "veamos",
        "a ver",
        "dejame",
        "investig",
        "buscando",
        "calculando",
        "hmm",
        "mmm"
      ],
      "chain": [
        {
          "e": "think",
          "ms": 1500
        },
        {
          "e": "look_up",
          "ms": 800
        }
      ]
    },
    {
      "words": [
        "error",
        "fallo",
        "fallido",
        "no pude",
        "no se pudo",
        "problema",
        "no funciona",
        "no encontr"
      ],
      "chain": [
        {
          "e": "worried",
          "ms": 1600
        },
        {
          "e": "sad",
          "ms": 800
        }
      ]
    },
    {
      "words": [
        "listo",
        "hecho",
        "completado",
        "terminado",
        "exito",
        "logrado",
        "perfecto",
        "bien hecho"
      ],
      "chain": [
        {
          "e": "joy",
          "ms": 900
        },
        {
          "e": "wink",
          "ms": 500
        }
      ]
    },
    {
      "words": [
        "lindo",
        "linda",
        "bonito",
        "hermos",
        "halag",
        "guapo",
        "adorable",
        "tierno"
      ],
      "chain": [
        {
          "e": "shy",
          "ms": 1500
        }
      ]
    },
    {
      "words": [
        "no entiendo",
        "confund",
        "extrano",
        "no estoy segur",
        "quizas",
        "tal vez"
      ],
      "chain": [
        {
          "e": "confused",
          "ms": 1400
        }
      ]
    },
    {
      "words": [
        "adios",
        "chao",
        "hasta luego",
        "nos vemos",
        "bye"
      ],
      "chain": [
        {
          "e": "happy",
          "ms": 800
        },
        {
          "e": "wink",
          "ms": 600
        }
      ]
    },
    {
      "words": [
        "cuidado",
        "advertencia",
        "atencion",
        "ojo",
        "riesgo"
      ],
      "chain": [
        {
          "e": "surprised",
          "ms": 600
        },
        {
          "e": "worried",
          "ms": 1300
        }
      ]
    }
  ]
}
''';
