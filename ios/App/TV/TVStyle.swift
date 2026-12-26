// AnyPlay для Apple TV: вигляд (той самий стиль, що в програмі на комп'ютері й телефоні): фіолетовий фон з теплим
// сяйвом, заголовки Oswald, текст Inter, кнопки однакового розміру. Фокус пульта: кнопка світлішає й трохи росте.
import UIKit
import CoreImage

enum TV
{
	static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> UIColor
	{
		UIColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: a)
	}

	static let bg1 = rgb(0x2b2740), bg2 = rgb(0x4a3558), bg3 = rgb(0x7a4a63)
	static let ink = rgb(0xf5f3f7), mute = UIColor(white: 1, alpha: 0.68), faint = UIColor(white: 1, alpha: 0.5)
	static let cyan = rgb(0x8fe3ff), gold = rgb(0xffd9a0), ok = rgb(0xc9f5d8), bad = rgb(0xff9a9a)
	static let pink = rgb(0xff4f8b), orange = rgb(0xff9a3c), dark = rgb(0x221d2e)

	/** Заголовки: Oswald (як у програмі); якщо шрифт не завантажився — вузький системний */
	static func display(_ size: CGFloat, _ weight: String = "SemiBold") -> UIFont
	{
		UIFont(name: "Oswald-" + weight, size: size) ?? .systemFont(ofSize: size, weight: weight == "Regular" ? .regular : .semibold)
	}

	static func body(_ size: CGFloat, _ weight: String = "Regular") -> UIFont
	{
		UIFont(name: "Inter-" + weight, size: size)
			?? .systemFont(ofSize: size, weight: weight == "SemiBold" ? .semibold : weight == "Medium" ? .medium : .regular)
	}

	/** Великі літери з розрядкою (як .kicker і заголовки на сторінці програми) */
	static func spaced(_ text: String, font: UIFont, color: UIColor, kern: CGFloat, upper: Bool = true, align: NSTextAlignment = .left) -> NSAttributedString
	{
		let p = NSMutableParagraphStyle()
		p.alignment = align
		p.lineBreakMode = .byWordWrapping
		return NSAttributedString(string: upper ? text.uppercased() : text, attributes: [.font: font, .foregroundColor: color, .kern: kern, .paragraphStyle: p])
	}

	static func label(_ text: String = "", font: UIFont, color: UIColor = TV.ink, lines: Int = 0) -> UILabel
	{
		let l = UILabel()
		l.text = text
		l.font = font
		l.textColor = color
		l.numberOfLines = lines
		return l
	}

	/** Звичайний текст з міжрядковим інтервалом */
	static func paragraph(_ text: String, size: CGFloat = 30, color: UIColor = TV.mute, align: NSTextAlignment = .left) -> NSAttributedString
	{
		let p = NSMutableParagraphStyle()
		p.lineSpacing = size * 0.32
		p.alignment = align
		return NSAttributedString(string: text, attributes: [.font: body(size), .foregroundColor: color, .paragraphStyle: p])
	}
}

/** Фон: фіолетовий перелив і тепле сяйво внизу праворуч */
final class TVBackground: UIView
{
	private let base = CAGradientLayer()
	private let glow = CAGradientLayer()
	private let glow2 = CAGradientLayer()

	override init(frame: CGRect)
	{
		super.init(frame: frame)
		isUserInteractionEnabled = false
		base.colors = [TV.bg1.cgColor, TV.bg2.cgColor, TV.bg3.cgColor]
		base.locations = [0, 0.55, 1]
		base.startPoint = CGPoint(x: 0.1, y: 0)
		base.endPoint = CGPoint(x: 0.9, y: 1)
		glow.type = .radial
		glow.colors = [TV.rgb(0xff9a5c, 0.55).cgColor, TV.rgb(0xff5f8f, 0.18).cgColor, UIColor.clear.cgColor]
		glow.locations = [0, 0.45, 1]
		glow.startPoint = CGPoint(x: 0.5, y: 0.5)
		glow.endPoint = CGPoint(x: 1, y: 1)
		glow2.type = .radial
		glow2.colors = [TV.rgb(0x6a5cff, 0.22).cgColor, UIColor.clear.cgColor]
		glow2.startPoint = CGPoint(x: 0.5, y: 0.5)
		glow2.endPoint = CGPoint(x: 1, y: 1)
		layer.addSublayer(base)
		layer.addSublayer(glow2)
		layer.addSublayer(glow)
	}

	required init?(coder: NSCoder) { fatalError() }

	override func layoutSubviews()
	{
		super.layoutSubviews()
		let b = bounds
		base.frame = b
		glow.frame = CGRect(x: b.width * 0.45, y: b.height * 0.35, width: b.width * 0.9, height: b.height * 1.2)
		glow2.frame = CGRect(x: -b.width * 0.3, y: -b.height * 0.5, width: b.width * 0.9, height: b.height * 1.1)
	}
}

/** Кнопка для пульта: однакова висота й шрифт, рівна ширина в рядку (UIStackView .fillEqually).
 *  Головна — рожево-помаранчева; звичайна — напівпрозора з рамкою. У фокусі: світліша, більша, з тінню */
final class TVButton: UIButton
{
	enum Kind { case primary, secondary }
	let kind: Kind
	private let fill = CAGradientLayer()
	private let title = UILabel()
	var onPress: (() -> Void)?
	static let height: CGFloat = 92

	init(_ text: String, kind: Kind = .secondary, action: (() -> Void)? = nil)
	{
		self.kind = kind
		onPress = action
		super.init(frame: .zero)
		layer.cornerRadius = 16
		fill.cornerRadius = 16
		fill.startPoint = CGPoint(x: 0, y: 0.5)
		fill.endPoint = CGPoint(x: 1, y: 0.5)
		layer.insertSublayer(fill, at: 0)
		title.textAlignment = .center
		title.adjustsFontSizeToFitWidth = true
		title.minimumScaleFactor = 0.7
		addSubview(title)
		setText(text)
		translatesAutoresizingMaskIntoConstraints = false
		heightAnchor.constraint(equalToConstant: TVButton.height).isActive = true
		addTarget(self, action: #selector(tapped), for: .primaryActionTriggered)
		paint(focused: false)
	}

	required init?(coder: NSCoder) { fatalError() }

	func setText(_ text: String)
	{
		title.attributedText = TV.spaced(text, font: TV.display(34), color: kind == .primary ? .white : TV.ink, kern: 3, align: .center)
		accessibilityLabel = text
		paint(focused: isFocused)
	}

	@objc private func tapped() { onPress?() }

	override func layoutSubviews()
	{
		super.layoutSubviews()
		fill.frame = bounds
		title.frame = bounds.insetBy(dx: 28, dy: 0)
	}

	private func paint(focused: Bool)
	{
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		switch kind
		{
		case .primary:
			fill.colors = focused ? [TV.rgb(0xff6a9c).cgColor, TV.rgb(0xffb15c).cgColor] : [TV.pink.cgColor, TV.orange.cgColor]
			layer.borderWidth = 0
		case .secondary:
			fill.colors = focused ? [UIColor(white: 1, alpha: 0.95).cgColor, UIColor(white: 1, alpha: 0.95).cgColor]
				: [UIColor(white: 1, alpha: 0.08).cgColor, UIColor(white: 1, alpha: 0.08).cgColor]
			layer.borderWidth = focused ? 0 : 2
			layer.borderColor = UIColor(white: 1, alpha: 0.25).cgColor
		}
		CATransaction.commit()
		if kind == .secondary, let t = title.attributedText
		{
			let m = NSMutableAttributedString(attributedString: t)
			m.addAttribute(.foregroundColor, value: focused ? TV.dark : TV.ink, range: NSRange(location: 0, length: m.length))
			title.attributedText = m
		}
		layer.shadowColor = (kind == .primary ? TV.pink : UIColor.black).cgColor
		layer.shadowOpacity = focused ? 0.55 : 0
		layer.shadowRadius = 26
		layer.shadowOffset = CGSize(width: 0, height: 12)
	}

	override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator)
	{
		let focused = context.nextFocusedView === self
		coordinator.addCoordinatedAnimations({
			self.transform = focused ? CGAffineTransform(scaleX: 1.07, y: 1.07) : .identity
			self.paint(focused: focused)
		}, completion: nil)
	}
}

/** Рядок кнопок однакової ширини (правило дизайну AnyPlay: рівні, симетричні кнопки) */
func tvRow(_ buttons: [UIView], spacing: CGFloat = 36) -> UIStackView
{
	let s = UIStackView(arrangedSubviews: buttons)
	s.axis = .horizontal
	s.distribution = .fillEqually
	s.spacing = spacing
	return s
}

/** Невелика плашка з текстом (PSN, час броні), як .chip на сторінці */
final class TVChip: UIView
{
	private let l = UILabel()

	init(_ text: String, color: UIColor = TV.ink)
	{
		super.init(frame: .zero)
		backgroundColor = UIColor(white: 1, alpha: 0.08)
		layer.cornerRadius = 12
		layer.borderWidth = 2
		layer.borderColor = UIColor(white: 1, alpha: 0.2).cgColor
		l.font = TV.body(28, "Medium")
		l.textColor = color
		l.text = text
		l.translatesAutoresizingMaskIntoConstraints = false
		addSubview(l)
		NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22), l.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
			l.topAnchor.constraint(equalTo: topAnchor, constant: 12), l.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)])
	}

	required init?(coder: NSCoder) { fatalError() }
}

/** Картка праворуч (QR-код, геймпад): напівпрозора, із закругленням */
final class TVCard: UIView
{
	let stack = UIStackView()

	override init(frame: CGRect)
	{
		super.init(frame: frame)
		backgroundColor = UIColor(white: 1, alpha: 0.07)
		layer.cornerRadius = 32
		layer.borderWidth = 2
		layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
		stack.axis = .vertical
		stack.alignment = .center
		stack.spacing = 26
		stack.translatesAutoresizingMaskIntoConstraints = false
		addSubview(stack)
		NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 44), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -44),
			stack.topAnchor.constraint(equalTo: topAnchor, constant: 44), stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -44)])
	}

	required init?(coder: NSCoder) { fatalError() }
}

/** QR-код посилання (вхід через Telegram, бронювання) — на білому квадраті, щоб камера телефона бачила його здалеку */
enum QR
{
	static func image(_ text: String, size: CGFloat) -> UIImage?
	{
		guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
		f.setValue(Data(text.utf8), forKey: "inputMessage")
		f.setValue("M", forKey: "inputCorrectionLevel")
		guard let out = f.outputImage else { return nil }
		let scale = max(1, floor(size / out.extent.width))
		let big = out.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
		guard let cg = CIContext().createCGImage(big, from: big.extent) else { return nil }
		return UIImage(cgImage: cg)
	}
}

final class QRView: UIView
{
	private let img = UIImageView()
	let side: CGFloat

	init(side: CGFloat)
	{
		self.side = side
		super.init(frame: .zero)
		backgroundColor = .white
		layer.cornerRadius = 24
		img.layer.magnificationFilter = .nearest
		img.contentMode = .scaleAspectFit
		img.translatesAutoresizingMaskIntoConstraints = false
		addSubview(img)
		translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: side), heightAnchor.constraint(equalToConstant: side),
			img.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22), img.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
			img.topAnchor.constraint(equalTo: topAnchor, constant: 22), img.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -22)])
	}

	required init?(coder: NSCoder) { fatalError() }

	func set(_ text: String?)
	{
		img.image = text.flatMap { QR.image($0, size: side * 2) }
		img.alpha = text == nil ? 0 : 1
	}
}

extension String
{
	/** ⏯ ✕ ○ як звичайні знаки тексту, а не кольорові емодзі (23.12: ⏯ у підказці вибивався зі стилю) */
	var textGlyphs: String { replacingOccurrences(of: "⏯", with: "⏯\u{FE0E}") }
}
