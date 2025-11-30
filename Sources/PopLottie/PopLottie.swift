import SwiftUI
import Foundation

#if canImport(UIKit)
import UIKit
#else//macos
import AppKit
typealias UIView = NSView
typealias UIColor = NSColor
typealias UIRect = NSRect
typealias UIViewRepresentable = NSViewRepresentable
#endif



internal struct LottieError : LocalizedError
{
	let description: String
	
	public init(_ description: String) {
		self.description = description
	}
	
	public var errorDescription: String? {
		description
	}
	
}


class RenderView : UIView
{
	//var wantsLayer: Bool	{	return true	}
	//	gr: don't seem to need this
	//override var wantsUpdateLayer: Bool { return true	}
	public var renderer : AnimationRenderer
	var vsync : VSyncer? = nil

#if os(macOS)
	override var isFlipped: Bool { return true	}
#endif
	
	required init?(coder: NSCoder)
	{
		fatalError("init(coder:) has not been implemented")
	}

	//	on macos this is CALayer? on ios, it's just CALayer. So this little wrapper makes them the same
	var viewLayer : CALayer?
	{
		return self.layer
	}
	
	var shapeRootLayer = CALayer()
	
	init(renderer:AnimationRenderer)
	{
		self.renderer = renderer;
		
		super.init(frame: .zero)
		// Make this a layer-hosting view. First set the layer, then set wantsLayer to true.
		
#if os(macOS)
		wantsLayer = true
		//self.needsLayout = true
#endif
		viewLayer!.addSublayer(shapeRootLayer)

		vsync = VSyncer(Callback: Render)
	}
	
	
	func startRenderLoop()
	{
		
	}


	
#if os(macOS)
	override func layout()
	{
		super.layout()
		OnContentsChanged()
	}
#else
	override func layoutSubviews()
	{
		super.layoutSubviews()
		OnContentsChanged()
	}
#endif
	
	func UpdateLayer(layer:CAShapeLayer,shape:AnimationShape)
	{
		//	gr: we need some caching here!
		//		esp with CreateCGPath
		
		CATransaction.begin()
		//	turn off animations for a change of the layer
		//	gr: there's still one ghosting after this, but that may be animation/lerping, rather than CALayer
		CATransaction.setDisableActions(true)
		
		layer.path = shape.CreateCGPath()
		layer.fillColor = shape.FillColour?.cgColor
		layer.strokeColor = shape.StrokeColour?.cgColor
		layer.lineWidth = CGFloat(shape.StrokeWidth)
		layer.fillRule = CAShapeLayerFillRule.evenOdd
		
		CATransaction.commit()
	}

	func OnContentsChanged()
	{
		let contentRect = self.bounds
		
		//shapeRootLayer.bounds = self.bounds
		shapeRootLayer.frame = contentRect
		
		let AnimFrame = renderer.Render(contentRect: contentRect)
		let Shapes = AnimFrame.GetShapes(IncludeDebug:false)
		
		while ( shapeRootLayer.sublayers?.count ?? 0 > Shapes.count )
		{
			shapeRootLayer.sublayers!.removeLast()
		}
		while ( shapeRootLayer.sublayers?.count ?? 0 < Shapes.count )
		{
			/*	gr: may need to do content flipping in an overloaded layer
			with
			-(BOOL)contentsAreFlipped {
				return YES;
			}
			 */
			shapeRootLayer.addSublayer( CAShapeLayer() )
		}

		//	update sublayers to match new shapes
		//	gr: todo: map these for animations, but make sure we keep the order that comes in
		if var SubLayers = shapeRootLayer.sublayers
		{
			for Index in 0...Shapes.count-1
			{
				let Layer = SubLayers[Index] as! CAShapeLayer
				let Shape = Shapes[Index]
				Layer.frame = contentRect
				//Layer.bounds = contentRect
				UpdateLayer( layer:Layer, shape:Shape )
			}
		}
	}
	
	@objc func Render()
	{
		//self.layer?.setNeedsDisplay()
		OnContentsChanged()
	}

}

struct RenderViewRep : UIViewRepresentable
{
	typealias UIViewType = RenderView
	typealias NSViewType = RenderView
	
	var renderer : AnimationRenderer
	
	init(renderer:AnimationRenderer)
	{
		self.renderer = renderer
		//contentLayer.contentsGravity = .resizeAspect
	}

	func makeUIView(context: Context) -> RenderView 
	{
		let view = RenderView(renderer: renderer)
		return view
	}
	
	func makeNSView(context: Context) -> RenderView
	{
		let view = RenderView(renderer: renderer)
		return view
	}

	//	gr: this occurs when the RenderViewRep() is re-initialised, (from uiview redraw)
	//		but the UIView underneath has persisted
	func updateUIView(_ view: RenderView, context: Context)
	{
		view.renderer = self.renderer
	}
	func updateNSView(_ view: RenderView, context: Context)
	{
		updateUIView(view,context: context)
	}
}


public struct PlayState
{
	//	these internal & external start times are sync-times, so XStartTime = Frame:0
	//	if both missing, we're paused on a frame number
	var syncTime : Date? = Date.now
	var frameNumber : FrameNumber = 0	//	only used when paused
	
	//	default init plays from start
	public init(PlayFromFrame:FrameNumber=0)
	{
		Play(FromFrame: PlayFromFrame)
	}
	
	public init(PausedAtFrame:FrameNumber)
	{
		Pause(FromFrame: PausedAtFrame)
	}
	
	public mutating func Play(FromFrame:FrameNumber?=nil)
	{
		let offset = TimeInterval( FromFrame ?? frameNumber )
		syncTime = Date.now - offset
	}
	
	//	this won't pause if there's an external clock!
	//	gr: throw if that's the case?
	public mutating func Pause(FromFrame:FrameNumber?=nil)
	{
		frameNumber = FromFrame ?? animTime
		syncTime = nil
	}
	
	public var animTime : FrameNumber
	{
		//	now -> old time is backwards
		if let startTime = syncTime
		{
			return -startTime.timeIntervalSinceNow
		}
		//	not sync'd, so we're sitting on a frame number
		return frameNumber
	}
	 
}


public struct LottieView : View, AnimationRenderer
{
	public var fileUrl : URL?=nil
	public var filename : String=""
	public var scaleMode = ScaleMode.ScaleToFit
	var animation : PathAnimation? = nil
	public var OnPreRender : (AnimationFrame)->Void

	@State var internalPlayState = PlayState()
	@Binding var exernalPlayState : PlayState?
	
	var animTime : FrameNumber
	{
		let Play = exernalPlayState ?? internalPlayState
		return Play.animTime
	}
	
	public static func OnPreRenderNoop(Anim:AnimationFrame)
	{
	}
	
	func Render(contentRect: CGRect) -> AnimationFrame
	{
		guard let anim = animation else
		{
			return AnimationFrame()
		}

		let AnimTime = animTime * 1.0
		let IncludeHiddenLayers = false	//	need to keep hidden layers to avoid CAShapeLayer implicit animations
		do
		{
			let Layers = try anim.RenderFrame(PlayTime: AnimTime, contentRect: contentRect, scaleMode: scaleMode, IncludeHiddenLayers: IncludeHiddenLayers)
			OnPreRender(Layers)
			return Layers
		}
		catch
		{
			print("LottieView::Render error \(error.localizedDescription)")
			return AnimationFrame()
		}
	}
	
	public init(resourceFilename:String)
	{
		let ResourceUrl = Bundle.main.url(forResource: resourceFilename, withExtension: "json")
		self.init( filename: ResourceUrl!, OnPreRender:LottieView.OnPreRenderNoop )
		self.filename = resourceFilename
	}
	
	//	keep closure at the end so we can do LottieView(){ ... }
	public init(resourceFilename:String,externalPlayState:Binding<PlayState?>=Binding.constant(nil),OnPreRender:@escaping (AnimationFrame)->Void=LottieView.OnPreRenderNoop)
	{
		let ResourceUrl = Bundle.main.url(forResource: resourceFilename, withExtension: "json")
		self.init( filename: ResourceUrl!, externalPlayState:externalPlayState, OnPreRender:OnPreRender )
		self.filename = resourceFilename
	}

	public init(filename:URL,externalPlayState:Binding<PlayState?>=Binding.constant(nil),OnPreRender:@escaping (AnimationFrame)->Void=LottieView.OnPreRenderNoop)
	{
		self.fileUrl = filename
		//	now just root
		//self.animation = LottieAnimation(filename: filename)
		self.OnPreRender = OnPreRender
		self._exernalPlayState = externalPlayState
	}

	//	use pre-existing/loaded doc
	public init(lottie:LottieRoot,OnPreRender:@escaping (AnimationFrame)->Void)
	{
		//	now just root
		//self.animation = LottieAnimation(lottie: lottie)
		self.OnPreRender = OnPreRender
		self._exernalPlayState = Binding.constant(nil)
	}

	public var body: some View
	{
		ZStack()
		{
			/*
			Rectangle()
				.foregroundColor(Color.red)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
		
			Text("\(animTime)secs")	//	this is not state, so wont update
				.font(.system(size: 20))
				.foregroundColor(Color.yellow)
			 */
			RenderViewRep(renderer: self)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
	}
}
