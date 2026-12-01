import SwiftUI

/// A4 printout, laid out like the official MUP and RFZO printouts.
struct PrintPage: View {
    let doc: CardDocument
    let cyrillic: Bool

    private func l(_ s: String) -> String { cyrillic ? Script.cyrillic(s) : Script.latin(s) }

    private var title: String {
        switch doc.kind {
        case .medical: return "Pregled kartice zdravstvenog osiguranja"
        case .vehicle: return "Čitač saobraćajne dozvole: štampa podataka"
        case .residencePermit: return "Čitač dozvole za boravak: štampa podataka"
        default: return "Čitač elektronske lične karte: štampa podataka"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().frame(height: 0.8)
            Text(l(title).uppercased())
                .font(.system(size: 13.5, weight: .regular))
                .padding(.vertical, 9).padding(.leading, 9)
            Rectangle().frame(height: 0.5)

            if let photo = doc.photo, let img = NSImage(data: photo) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 120, height: 159).clipped()
                    .overlay(Rectangle().stroke(lineWidth: 0.5))
                    .padding(.top, 14)
            }

            ForEach(doc.groups, id: \.self) { g in
                Rectangle().frame(height: 1).padding(.top, 14)
                Text(l(g.title)).font(.system(size: 11.1)).padding(.leading, 9).padding(.vertical, 7)
                Rectangle().frame(height: 0.5).padding(.bottom, 6)
                ForEach(g.fields, id: \.self) { f in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(l(f.label) + ":").frame(width: 150, alignment: .leading)
                        Text(l(f.value)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 10.5))
                    .padding(.leading, 9).padding(.vertical, 3)
                }
            }

            Rectangle().frame(height: 1).padding(.top, 14)
            Text(l("Datum štampe") + ": " + Date().formatted(Date.VerbatimFormatStyle(format: "\(day: .twoDigits).\(month: .twoDigits).\(year: .defaultDigits).", timeZone: .current, calendar: .current)))
                .font(.system(size: 10.5)).padding(.leading, 9).padding(.top, 8)
            Spacer()
            Text(l("Podaci su pročitani sa čipa dokumenta. Ovaj izveštaj nije zvanična isprava."))
                .font(.system(size: 8)).foregroundStyle(.black.opacity(0.6))
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 59).padding(.top, 59).padding(.bottom, 40)
        .frame(width: Output.pageSize.width, height: Output.pageSize.height, alignment: .topLeading)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}
