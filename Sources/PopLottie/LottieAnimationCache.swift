/*
 
	gr: this was specific to loading assets simply from swiftui without storing
		stateobjects everywhere...
		Is it still good?
*/
import Foundation


var LottieAnimationCache : [URL:LottieLoadWrapper] = [:]


func GetLottieAnimation(Url:URL) async throws -> LottieRoot
{
	//	if it doesnt exist, start loading it... also need pending loads...
	var Loader = LottieAnimationCache[Url]
	if Loader == nil
	{
		Loader = LottieLoadWrapper(Url: Url)
		LottieAnimationCache[Url] = Loader
	}
	
	return try await Loader!.WaitForAnimation()
}


//	we need a wrapper to keep the state of the load, so we
//	- dont load 100 of the same anims at once
//	- dont keep reloading bad anims
class LottieLoadWrapper
{
	//var root : Root? = nil		//	finished load
	var animationPromise = GrahamsPromise<LottieRoot>() //Task<Root,Error>
	//var loadTaskPromise = Task<Root,Never>
	
	//	url is also dictionary key
	init(Url:URL)
	{
		/*loadTaskPromise =*/ Task
		{
			return try await Load(Url:Url)
		}
	}
	
	func Load(Url:URL) async throws -> LottieRoot
	{
		do
		{
			print("Decoding lottie animation \(Url)")
			let Json = try String(contentsOf: Url)
			let JsonData = Json.data(using: .utf8)!
			let Animation = try JSONDecoder().decode( LottieRoot.self, from: JsonData )
			animationPromise.resolve(Animation)
			return Animation
		}
		catch
		{
			print(error)
			animationPromise.reject(error)
			throw error
		}
	}
	
	public func WaitForAnimation() async throws -> LottieRoot
	{
		return try await animationPromise.Wait()
	}
}
