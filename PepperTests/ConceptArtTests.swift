import UIKit
import XCTest

@testable import Pepper

final class ConceptArtTests: XCTestCase {
  func testNamesFindTheirDrawing() {
    let cases: [(String, ConceptArt)] = [
      ("Supermercado", .super), ("COLMADO DOÑA ANA", .super), ("súper", .super),
      ("Gasolina del carro", .gas), ("Seguro del carro", .seguro), ("Uber", .carro),
      ("Uber Eats", .salidas), ("Nómina", .trabajo), ("Sueldo quincenal", .trabajo),
      ("Pago de luz", .luz), ("EDESUR", .luz), ("Internet", .internet), ("Claro", .telefono),
      ("Alquiler", .vivienda), ("Limpieza de la casa", .limpieza), ("Casa", .vivienda),
      ("Compras de ropa", .ropa), ("Compras", .super), ("Préstamo", .banco),
      ("Regalos de Navidad", .regalo), ("Clases de inglés", .estudio), ("NETFLIX.COM", .pantalla),
      ("Bares", .bar), ("Autobuses", .bus), ("Fondo de emergencia", .alcancia),
      ("Fondo de inversión", .inversion), ("Viaje a Samaná", .maleta), ("Médicos", .farmacia),
    ]
    for (name, art) in cases { XCTAssertEqual(ConceptArt.find(name), art, name) }
  }

  func testTheCategoryIsUsedOnlyWhenTheNameSaysNothing() {
    XCTAssertEqual(ConceptArt.find("Don Pepe", category: "Restaurantes"), .salidas)
    XCTAssertEqual(ConceptArt.find("Farmacia Don Pepe", category: "Restaurantes"), .farmacia)
  }

  func testWordsInsideOtherWordsDoNotCount() {
    // "bar" in Bárbara, "gas" in Vargas, "ron" in Aarón.
    for name in ["Bárbara", "Vargas", "Aarón", "Juan Pérez", "", "1234"] {
      XCTAssertNil(ConceptArt.find(name), name)
    }
  }

  func testInitialIsTheFirstLetter() {
    XCTAssertEqual(ConceptArt.initial("juan pérez"), "J")
    XCTAssertEqual(ConceptArt.initial("  24 Óscar"), "Ó")
    XCTAssertNil(ConceptArt.initial("1234"))
  }

  func testEveryDrawingExistsAndNoSynonymRepeats() {
    var owner: [[String]: ConceptArt] = [:]
    for art in ConceptArt.allCases {
      XCTAssertNotNil(UIImage(named: art.asset), art.asset)
      for synonym in art.synonyms {
        let words = ConceptArt.words(synonym)
        XCTAssertNil(owner[words], "\(synonym): \(art) y \(String(describing: owner[words]))")
        owner[words] = art
      }
    }
  }
}
