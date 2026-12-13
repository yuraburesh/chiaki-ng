// AnyPlay для iPhone та iPad: запуск програми.
// Вікно створює сцена (SceneDelegate): нові iOS не запускають програму без сцен («UIScene life cycle is required»).
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate
{
	func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool
	{
		GamepadInput.shared.start()
		Quality.startWatching()   // 183: мобільний інтернет чи Wi-Fi (через мобільний не вище 720p)
		return true
	}

	// 147: програму закрили (змахнули) посеред гри — чемно відпускаємо приставку, щоб з іншого пристрою можна було
	// підключитись одразу, а не чекати, поки PS5 сама вирішить, що гравця нема
	func applicationWillTerminate(_ application: UIApplication)
	{
		GameViewController.active?.terminateNow()
	}

	func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration
	{
		let c = UISceneConfiguration(name: "Default", sessionRole: session.role)
		c.delegateClass = SceneDelegate.self
		return c
	}
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate
{
	var window: UIWindow?

	func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions)
	{
		guard let ws = scene as? UIWindowScene else { return }
		let w = UIWindow(windowScene: ws)
		w.rootViewController = HomeViewController()
		w.overrideUserInterfaceStyle = .dark
		w.makeKeyAndVisible()
		window = w
	}
}
