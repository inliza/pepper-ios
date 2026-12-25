import SwiftUI

/// The drawing that stands for a purchase, a payment or an income, chosen from the words in its name.
///
/// To add a drawing: put its SVG in the asset catalog, add a case here and list its synonyms.
enum ConceptArt: String, CaseIterable {
  case agua, alcancia, arreglos, avion, banco, bar, bebe, belleza, bus, cafe, carro, cine
  case computadora, documento, donacion, estudio, farmacia, flores, gas, gimnasio, internet
  case inversion, juego, limpieza, luz, maleta, mascota, moneda, muebles, musica, pantalla
  case parqueo, persona, regalo, ropa, salidas, seguro, `super`, tarjeta, telefono, tienda
  case trabajo, vivienda

  /// The first word of the name that means something decides. When a phrase and a word start at the
  /// same place, the phrase wins. The category is only read when the name says nothing.
  static func find(_ name: String, category: String? = nil) -> ConceptArt? {
    match(name) ?? category.flatMap(match)
  }

  /// Shown in a circle when no drawing fits.
  static func initial(_ name: String) -> String? {
    name.first(where: \.isLetter).map { String($0).uppercased() }
  }

  var asset: String {
    switch self {
    case .estudio: "PepperTab-classes"
    case .internet: "PepperTab-wifi"
    case .luz: "PepperTab-electricity"
    case .maleta: "PepperHome-suitcase"
    case .persona: "PepperTab-person"
    case .telefono: "PepperTab-phone"
    case .trabajo: "PepperTab-work"
    case .vivienda: "PepperTab-home"
    default: "PepperExpense-" + rawValue
    }
  }

  /// Written as people say them. Accents, capitals and plurals are ignored.
  var synonyms: [String] {
    switch self {
    case .agua: ["agua", "botellón", "acueducto", "caasd", "inapa", "coraasan"]
    case .alcancia:
      ["ahorro", "alcancía", "fondo", "emergencia", "cooperativa", "san semanal", "san quincenal",
       "san mensual", "pago del san", "cuota del san"]
    case .arreglos:
      ["reparación", "arreglo", "plomero", "electricista", "albañil", "pintura", "ferretería",
       "construcción", "herramienta", "taller", "mecánico", "mantenimiento"]
    case .avion:
      ["vuelo", "avión", "aerolínea", "aeropuerto", "pasaporte", "arajet", "jetblue", "copa airlines",
       "american airlines", "boleto aéreo", "pasaje aéreo"]
    case .banco:
      ["banco", "préstamo", "hipoteca", "cuota del carro", "comisión bancaria", "cargo bancario",
       "banreservas", "bhd", "apap", "popular", "scotiabank", "financiamiento", "deuda"]
    case .bar:
      ["bar", "cerveza", "trago", "discoteca", "ron", "vino", "licor", "liquor store", "bebida",
       "vida nocturna"]
    case .bebe: ["bebé", "pañal", "niñera", "guardería", "fórmula infantil", "leche del bebé"]
    case .belleza:
      ["salón", "peluquería", "barbería", "barbero", "uñas", "belleza", "maquillaje", "spa",
       "cosmético", "perfume", "cuidado personal"]
    case .bus:
      ["autobús", "autobuses", "guagua", "metro", "teleférico", "omsa", "concho", "motoconcho", "pasaje",
       "caribe tours", "transporte público"]
    case .cafe: ["café", "cafetería", "starbucks", "desayuno", "panadería", "repostería"]
    case .carro:
      ["carro", "vehículo", "auto", "uber", "taxi", "didi", "indrive", "cabify", "peaje",
       "paso rápido", "goma", "marbete", "transporte", "car wash", "lavado del carro"]
    case .cine: ["cine", "película", "palacio del cine", "caribbean cinemas", "teatro"]
    case .computadora:
      ["computadora", "laptop", "software", "hosting", "dominio", "icloud", "google one", "chatgpt",
       "openai", "claude", "anthropic", "microsoft", "adobe", "tecnología", "electrónica", "github"]
    case .documento:
      ["impuesto", "dgii", "multa", "notario", "abogado", "legal", "trámite", "factura", "itbis",
       "contador", "licencia"]
    case .donacion: ["donación", "diezmo", "ofrenda", "iglesia", "caridad", "fundación"]
    case .estudio:
      ["colegio", "escuela", "universidad", "clase", "curso", "matrícula", "libro", "educación",
       "útiles escolares", "maestría", "tutoría", "librería"]
    case .farmacia:
      ["farmacia", "salud", "medicina", "medicamento", "médico", "doctor", "doctora", "clínica",
       "hospital", "dentista", "odontólogo", "laboratorio", "terapia", "psicólogo", "consulta médica",
       "óptica", "lentes", "vitamina"]
    case .flores: ["flores", "floristería", "jardín", "planta", "vivero"]
    case .gas:
      ["gasolina", "combustible", "gas", "gasoil", "propano", "gnv", "glp", "texaco", "shell", "esso",
       "totalenergies", "sunix", "tropigas", "propagas"]
    case .gimnasio:
      ["gimnasio", "gym", "crossfit", "yoga", "pilates", "smart fit", "deporte", "entrenador",
       "suplemento"]
    case .internet: ["internet", "wifi", "wi fi", "fibra", "cable", "starlink", "tricom", "wind telecom"]
    case .inversion:
      ["inversión", "certificado", "interés", "dividendo", "rendimiento", "acciones", "bolsa de valores",
       "fondo de inversión", "cripto", "bitcoin"]
    case .juego: ["juego", "videojuego", "playstation", "xbox", "nintendo", "steam", "lotería", "banca"]
    case .limpieza: ["limpieza", "detergente", "lavandería", "tintorería", "doméstica", "basura"]
    case .luz:
      ["luz", "electricidad", "energía", "edesur", "edeeste", "edenorte", "inversor", "planta eléctrica"]
    case .maleta:
      ["viaje", "vacaciones", "hotel", "airbnb", "booking", "resort", "turismo", "maleta", "excursión"]
    case .mascota:
      ["mascota", "perro", "perra", "gato", "gata", "veterinario", "veterinaria", "purina",
       "comida del perro", "comida del gato"]
    case .moneda:
      ["efectivo", "propina", "reembolso", "devolución", "cashback", "remesa", "dinero", "cambio",
       "retiro", "cajero"]
    case .muebles: ["mueble", "mueblería", "ikea", "sofá", "cama", "colchón", "decoración", "electrodoméstico", "nevera"]
    case .musica: ["música", "spotify", "apple music", "concierto", "instrumento", "guitarra"]
    case .pantalla:
      ["netflix", "streaming", "disney", "hbo", "prime video", "youtube", "paramount",
       "crunchyroll", "televisor", "televisión", "tv", "suscripción", "entretenimiento"]
    case .parqueo: ["parqueo", "parking", "estacionamiento", "parquímetro", "valet"]
    case .persona:
      ["mamá", "papá", "mami", "papi", "hermano", "hermana", "hijo", "hija", "familia", "familiar",
       "esposo", "esposa", "tía", "tío", "abuela", "abuelo", "pensión alimenticia"]
    case .regalo: ["regalo", "cumpleaños", "navidad", "boda", "aniversario", "angelito", "fiesta"]
    case .ropa: ["ropa", "zapato", "tenis", "camisa", "pantalón", "vestido", "zara", "shein", "accesorio"]
    case .salidas:
      ["restaurante", "almuerzo", "cena", "comida", "comer", "salida", "alimentación", "pizza", "sushi",
       "hamburguesa", "burger", "pollo", "helado", "merienda", "picapollo", "chimi", "mcdonalds",
       "wendys", "kfc", "uber eats", "pedidosya", "delivery"]
    case .seguro: ["seguro", "póliza", "ars", "humano seguros", "mapfre"]
    case .super:
      ["supermercado", "súper", "colmado", "mercado", "compra del mes", "víveres",
       "despensa", "carnicería", "jumbo", "la sirena", "bravo", "supermercado nacional", "pricesmart",
       "carrefour", "plaza lama", "aprezio"]
    case .tarjeta: ["tarjeta", "visa", "mastercard", "american express", "amex", "estado de cuenta"]
    case .telefono:
      ["teléfono", "celular", "recarga", "claro", "altice", "viva", "plan móvil", "minutos"]
    case .tienda: ["tienda", "amazon", "temu", "ebay", "aliexpress", "mall", "venta", "negocio", "courier"]
    case .trabajo:
      ["nómina", "sueldo", "salario", "trabajo", "honorario", "quincena", "regalía", "bono", "bonificación",
       "comisión", "freelance", "consultorio", "cliente", "proyecto", "cobro", "ingreso"]
    case .vivienda: ["alquiler", "renta", "condominio", "apartamento", "vivienda"]
    }
  }

  /// Too general to win over any other word: "compras de ropa" is about clothes.
  private var general: [String] {
    switch self {
    case .super: ["compras"]
    case .vivienda: ["casa", "hogar"]
    default: []
    }
  }

  private struct Entry { let words: [String]; let art: ConceptArt }
  private static func index(_ words: (ConceptArt) -> [String]) -> [String: [Entry]] {
    Dictionary(
      grouping: allCases.flatMap { art in words(art).map { Entry(words: Self.words($0), art: art) } },
      by: { $0.words.first ?? "" }
    ).mapValues { $0.sorted { $0.words.count > $1.words.count } }
  }
  private static let specific = index(\.synonyms)
  private static let loose = index(\.general)

  private static func match(_ text: String) -> ConceptArt? {
    let words = words(text)
    for entries in [specific, loose] {
      for start in words.indices {
        if let hit = entries[words[start]]?.first(where: { words[start...].starts(with: $0.words) }) {
          return hit.art
        }
      }
    }
    return nil
  }

  /// Lowercase words without accents or plural endings. Both the names and the synonyms go through it.
  static func words(_ text: String) -> [String] {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_DO"))
      .split { !$0.isLetter && !$0.isNumber }
      .map { word in
        var stem = word
        if stem.count > 3, stem.last == "s" { stem.removeLast() }
        if stem.count > 3, stem.last == "e" { stem.removeLast() }
        return String(stem)
      }
  }
}

/// The drawing for a name, or a tile with its initial.
struct ConceptIcon: View {
  let name: String
  var category: String?
  var size: CGFloat = 44

  var body: some View {
    let art = ConceptArt.find(name, category: category)
    let initial = art == nil ? ConceptArt.initial(name) : nil
    Group {
      if let initial {
        LetterTile(text: initial, size: size)
      } else {
        Image((art ?? .moneda).asset).resizable().scaledToFit().frame(width: size, height: size)
      }
    }.accessibilityHidden(true)
  }
}

/// One or two letters where there is no drawing.
struct LetterTile: View {
  let text: String
  var size: CGFloat = 38

  var body: some View {
    Text(text).font(.system(size: size * 0.35, weight: .semibold)).foregroundStyle(Color.pepper)
      .frame(width: size, height: size)
      .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: size * 0.34))
      .accessibilityHidden(true)
  }
}
