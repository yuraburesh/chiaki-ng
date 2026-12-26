// AnyPlay для iPhone та iPad: екран Параметрів, де кнопку PS геймпада віддають програмі (див. HomeButton у GamepadInput.swift)
import UIKit

extension HomeButton
{
	static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}

extension UIViewController
{
	/** Відкрити екран кнопки Home; якщо система його не відкрила — сказати, де він */
	func openHomeSettings()
	{
		if HomeButton.openSettings() { return }
		let a = UIAlertController(title: tr("Кнопка PS на геймпаді"), message: tr("Відкрий «Параметри» на {0}, далі «Загальні», «Ігровий контролер», «Кнопка Home» і додай AnyPlay до списку програм. Геймпад у цей час має бути ввімкнений.", HomeButton.device), preferredStyle: .alert)
		a.addAction(UIAlertAction(title: tr("Зрозуміло"), style: .default))
		(presentedViewController ?? self).present(a, animated: true)
	}
}
