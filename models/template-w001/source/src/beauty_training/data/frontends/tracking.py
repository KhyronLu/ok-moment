"""Source-bound TrackPose GRAY8 crop and SiamRPN arithmetic candidate.

No SDK, App dependency, or runtime hook. Sampling leaf1009cd734/100992510;
anchors1009cb440; window1009cb77c; regression1009d05bc. Captured arithmetic
boundaries are exact; independent network inference has measured numeric error.
"""
import math,ctypes
import numpy as np
from .alignment import F,_array,_rotation_native,invert_3x3_native,CropTransform,transform_points_native

_libm=ctypes.CDLL(None)
_expf=_libm.expf;_expf.argtypes=[ctypes.c_float];_expf.restype=ctypes.c_float
_cosf=_libm.cosf;_cosf.argtypes=[ctypes.c_float];_cosf.restype=ctypes.c_float
def expf(x):
    a=np.asarray(x,dtype='f4')
    return np.array([_expf(float(v)) for v in a.ravel()],dtype='f4').reshape(a.shape)

from .template import template_input, context_geometry


def classify_roll(logits, current_roll, *, threshold=.8174):
    x=_array(logits).ravel();best=int(np.argmax(x));total=F(0)
    for v in x:total=F(total+F(_expf(float(v))))
    probability=F(F(_expf(float(x[best])))/total)
    delta=F(0)
    if probability>F(threshold):delta=F(F(F(F(best)*F(360))/F(len(x)))-F(180))
    roll=F(F(current_roll)+delta)
    if roll>F(180):roll=F(roll-F(360))
    return {'roll_degrees':roll,'class_index':best,'probability':probability,'delta_degrees':delta}


def anchors_and_window(*,ratios=(.5,.75,1.,1.33,2.),stride=4,score_size=9,exemplar_size=63,context_amount=.5):
    # 1009cb000: int(round(exemplar/(1+2*context)))/stride, integer division.
    scale=int(float(F(F(exemplar_size)/F(F(F(context_amount)+F(context_amount))+F(1))))+.5)//stride
    wh=[]
    for ratio in ratios:
        r=F(ratio);w=int(float(F(np.sqrt(F(F(stride*stride)/r))))+.5)
        h=int(F(r*F(w)));wh.append((F(w*scale),F(h*scale)))
    coords=np.array([F(-(score_size//2)*stride+i*stride) for i in range(score_size)],dtype='f4')
    anchors=np.array([[cx,cy,w,h] for w,h in wh for cy in coords for cx in coords],dtype='f4')
    hanning=np.array([F(.5-.5*math.cos(float(i)*(2*math.pi)/(score_size-1))) for i in range(score_size)],dtype='f4')
    window=F(hanning[:,None]*hanning[None,:]).ravel()
    return anchors,np.tile(window,len(ratios))


def decode_track(scores,deltas,box,*,penalty_k=.5,window_influence=.5,lr=.6,roll_degrees=0.,smoother=None,iou_threshold=.97):
    """1009d05bc core. Returns pre-bilateral ROI; expf/kernel parity unverified.

    scores nativeCHW[10,9,9], deltasCHW[20,9,9]. Arrays copied because native
    mutates temporary logits/deltas. Current tensor layout groups all background
    anchors then all foreground anchors; deltas groups tx,ty,tw,th.
    """
    b=np.asarray(box,dtype=np.int32);geo=context_geometry(b)
    anchor,window=anchors_and_window();K=len(anchor)
    s=_array(scores).reshape(2,K);d=_array(deltas).reshape(4,K).copy()
    ea=expf(s[0]);eb=expf(s[1]);prob=F(eb/F(ea+eb))
    d[0]=F(anchor[:,0]+F(d[0]*anchor[:,2]));d[1]=F(anchor[:,1]+F(d[1]*anchor[:,3]))
    d[2]=F(expf(d[2])*anchor[:,2]);d[3]=F(expf(d[3])*anchor[:,3])
    scale=geo['scale_z'];target=F(geo['size_wh']*scale)
    def sz(w,h):
        p=F(F(w+h)*F(.5));return F(np.sqrt(F(F(w+p)*F(h+p))))
    def change(x):return np.maximum(x,F(F(1)/x))
    sc=change(F(sz(d[2],d[3])/sz(target[0],target[1])))
    rc=change(F(F(target[0]/target[1])/F(d[2]/d[3])))
    penalty=expf(F(-F(penalty_k)*F(F(sc*rc)-F(1))))
    raw=F(penalty*prob);ranking=F(F(raw*F(F(1)-F(window_influence)))+F(F(window_influence)*window))
    best=int(np.argmax(ranking));rate=F(F(penalty[best]*prob[best])*F(lr))
    center=F(geo['center']+F(d[:2,best]/scale))
    old=F(target/scale);pred=F(d[2:,best]/scale)
    wh=F(F(old*F(F(1)-rate))+F(pred*rate));radius=F(wh*F(.5))
    # Native FCVTZS(double(float32_coordinate)+.5), not float32+.5 here.
    roi=np.trunc(np.concatenate((F(center-radius),F(center+radius))).astype(np.float64)+.5).astype(np.int32)
    # 1009d2a30..2b68: rotate rectangle center back, keep dimensions.
    rc0=F((roi[:2].astype('f4')+roi[2:].astype('f4'))*F(.5))
    c=transform_points_native(rc0[None],_rotation_native(geo['center'],-F(roll_degrees)))[0]
    r=F((roi[2:]-roi[:2]).astype('f4')*F(.5))
    image_roi=np.trunc(np.concatenate((F(c-r),F(c+r))).astype(np.float64)+.5).astype(np.int32)
    if smoother is not None:
        image_roi=np.trunc(smoother.update(image_roi.astype('f4'),iou_threshold).astype('f8')+.5).astype('i4')
    align_box=alignment_box(image_roi,roll_degrees)
    return {'roi_ltrb':image_roi,'alignment_box':align_box,'pre_rotation_roi':roi,'anchor_index':best,'probability':prob[best],
            'penalty':penalty[best],'update_rate':rate,'geometry':geo,
            'numerical_status':'recovered arithmetic candidate; host libm and NumPy SVD, not original SDK equivalence'}


def alignment_box(roi,roll):
    """1009d2c20..d00: angle-dependent axis box stored at result+0x10.

    This is the aligner's crop box. TrackPose's next search retains result+0.
    It is not a general rotated-rectangle enclosing box (native uses cos(2r)).
    """
    b=_array(roi,(4,));c=F(F(b[:2]+b[2:])*F(.5));w,h=F(b[2:]-b[:2])
    # Native roll*double(pi)/180 -> float32, then double angle in float32.
    angle=F(float(F(roll))*math.pi/180.);s=F(_cosf(float(F(angle+angle))))
    halfdiff=F(F(h-w)*F(.5));average=F(F(w+h)*F(.5))
    width=F(average+F(s*F(F(h-w)*F(-.5))))
    height=F(average+F(s*halfdiff));r=F(np.array([width,height],dtype='f4')*F(.5))
    return np.trunc(np.concatenate((F(c-r),F(c+r))).astype('f8')+.5).astype('i4')


def _exp_neon(x):
    """Literal non-FMA polynomial from1009d3f1c, lanes independent."""
    def bits(n):return np.array(n,dtype='u4').view('f4')
    x=np.clip(_array(x),bits(0xc2b0c0a5),bits(0x42b0c0a6)).astype('f4')
    y=F(F(x*bits(0x3fb8aa3b))+F(.5));n=np.trunc(y).astype('f4');n=F(n-(n>y).astype('f4'))
    x=F(x-F(n*bits(0x3f318000)));x=F(x-F(n*bits(0xb95e8083)))
    p=F(F(x*bits(0x39506967))+bits(0x3ab743ce))
    for coefficient in (0x3c088908,0x3d2aa9c1,0x3e2aaaaa,0x3f000000):p=F(F(x*p)+bits(coefficient))
    p=F(F(F(x*x)*p)+x);p=F(p+F(1))
    power=((n.astype('i4')<<23)+0x3f800000).astype('u4').view('f4')
    return F(power*p)


def _three_box_overlap(boxes):
    """1009d3c64: intersection-of-three / union-of-three, integer geometry."""
    b=_array(boxes,(3,4))
    def intersection(selected):
        # Every min/max step is converted to signed integer in the native leaf.
        z=np.trunc(b[selected[0]]).astype('i4')
        for j in selected[1:]:z=np.trunc(np.r_[np.maximum(z[:2],b[j,:2]),np.minimum(z[2:],b[j,2:])]).astype('i4')
        wh=z[2:]-z[:2]
        return int(wh[0]*wh[1]) if np.all(wh>0) else 0
    common=intersection([0,1,2])
    if not common:return F(0)
    areas=[int(F(F(r[2]-r[0])*F(r[3]-r[1]))) for r in b]
    union=sum(areas)+common-sum(intersection(pair)for pair in ([0,1],[1,2],[0,2]))
    return F(F(common)/F(union))


class BilateralBoxSmoother:
    """State owner for1009d37c0; default N4 from1009d330c/be11c.

    Native raw history has N boxes and filtered history has three. New instances
    are padded with the first observation. Output replaces the latest filtered
    observation. This does not smooth landmarks or update template features.
    """
    def __init__(self):
        self.raw=[];self.filtered=[]
        self.weights=np.array([0x3d423b44,0x3e2718a3,0x3eb0611d,0x3ee3cb28],dtype='u4').view('f4')
        self.last_overlap=None
    def update(self,box,iou_threshold=.97):
        b=_array(box,(4,)).copy()
        if not self.raw:self.raw=[b.copy()for _ in range(4)]
        self.raw=self.raw[1:]+[b.copy()]
        if not self.filtered:self.filtered=[b.copy()for _ in range(3)]
        self.filtered=self.filtered[1:]+[b.copy()]
        overlap=_three_box_overlap(self.filtered);self.last_overlap=overlap
        if overlap>F(iou_threshold):out=self.filtered[1].copy()
        elif overlap<F(.85):out=b.copy()
        else:
            dx=F(b[0]-b[2]);dy=F(b[1]-b[3])
            sigma=F(F(np.sqrt(F(F(dx*dx)+F(dy*dy))))*F(.125))
            raw=np.array(self.raw,dtype='f4');diff=F(raw-raw[-1]);distance=F(-F(diff*diff)/F(sigma*sigma))
            weights=F(_exp_neon(distance)*self.weights[:,None]);total=np.zeros(4,dtype='f4')
            for weight in weights:total=F(weight+total)
            weights=F(weights*F(F(1)/total));out=np.zeros(4,dtype='f4')
            for row,weight in zip(raw,weights):out=F(out+F(weight*row))
            if overlap<F(.9):
                t=F(F(overlap-F(.85))/F(F(.9)-F(.85)));out=F(F(out*t)+F(b*F(F(1)-t)))
        self.filtered[-1]=out.copy()
        return out


def _pair_iou(a,b):
    a=np.asarray(a,dtype='i4');b=np.asarray(b,dtype='i4')
    wh=np.minimum(a[2:],b[2:])-np.maximum(a[:2],b[:2])
    if np.any(wh<=0):return F(0)
    common=int(wh[0]*wh[1]);area=lambda q:int((q[2]-q[0])*(q[3]-q[1]))
    return F(F(common)/F(area(a)+area(b)-common))


class Face106Controller:
    """Recovered single-face cold→tracking arithmetic/controller candidate.

    Supply independently reconstructed TrackPoseNetwork and align FaceNetwork.
    `start` corresponds to cold1009fc070 for an already selected detector box;
    `track` corresponds to1009fd668. No detection or SDK licensing/runtime code.
    Original expf and F32 SVD remain numerically non-exact, and model inference
    has its own validation limits. A caller must not advertise pixel equality
    from this controller alone. Mean pose is supplied from the selected model.
    """
    def __init__(self,template_network,align_network,mean_pose,*,size=192,
                 crop_ratio=.1,iou_threshold=.97,use_bilateral_smooth=True,
                 roll_threshold=.8174,roll_estimator=None,align_threshold=2.5,
                 quality_threshold=6.,roll_update_threshold=.5):
        from .alignment import affine_roll_candidate
        self.template=template_network;self.align=align_network;self.mean_pose=_array(mean_pose)
        self.size=size;self.crop_ratio=crop_ratio;self.iou_threshold=iou_threshold
        self.use_bilateral_smooth=use_bilateral_smooth;self.roll_threshold=roll_threshold
        self.align_threshold=F(align_threshold);self.quality_threshold=F(quality_threshold)
        self.roll_update_threshold=F(roll_update_threshold)
        self.roll_estimator=roll_estimator or affine_roll_candidate
        self.smoother=BilateralBoxSmoother();self.state=None;self.history=[]
    @staticmethod
    def _outputs(value):return value[0] if isinstance(value,tuple) else value
    def _initialize(self,gray,box,roll):
        crop=template_input(gray,box,roll,kind='initialize')
        output=self._outputs(self.template.initialize(crop['tensor']))
        return crop,output
    def _regress(self,gray,box,roll):
        crop=template_input(gray,box,roll,kind='track')
        output=self._outputs(self.template.track(crop['tensor']))
        record=decode_track(output['convolution18'],output['convolution16'],box,
                            roll_degrees=roll,smoother=self.smoother if self.use_bilateral_smooth else None,
                            iou_threshold=self.iou_threshold)
        return crop,output,record
    def _align(self,gray,box,roll):
        from .alignment import preprocess106,postprocess106
        crop=preprocess106(gray,box,roll,size=self.size,crop_ratio=self.crop_ratio)
        output=self._outputs(self.align.infer(crop['tensor']))
        points=postprocess106(output['result'],crop['transform'])
        if F(np.asarray(output['face_score']).ravel()[0])<self.align_threshold:
            raise RuntimeError('native alignment quality gate rejected this face')
        return points,crop,output
    def start(self,gray,detector_box,initial_roll=360.):
        from .alignment import roi_from_points_and_roll
        if self.state is not None:raise RuntimeError('controller already initialized')
        box=np.asarray(detector_box,dtype='i4');roll=F(initial_roll)
        classify_crop,classification=self._initialize(gray,box,roll)
        rotation=classify_roll(classification['innerproduct2'],roll,threshold=self.roll_threshold)
        roll=rotation['roll_degrees']
        # Native runs a separate init partial graph after orientation selection.
        exemplar,_=self._initialize(gray,box,roll)
        search,track_output,record=self._regress(gray,box,roll)
        points,align_crop,align_output=self._align(gray,record['roi_ltrb'],roll)
        selected=points[:len(self.mean_pose)];refined_roll,affine=self.roll_estimator(selected,self.mean_pose)
        refined_box,bounds=roi_from_points_and_roll(selected,refined_roll)
        rebuilt,_=self._initialize(gray,refined_box,refined_roll)
        self.state={'roi_ltrb':refined_box.copy(),'roll_degrees':F(refined_roll),
                    'comparison_box':bounds.copy(),'cached_roi':refined_box.copy()}
        result={'points106':points,'crop_roi':record['roi_ltrb'],'crop_roll':roll,
                'next_state':dict(self.state),'rotation_classification':rotation,
                'track_record':record,'affine':affine,'align_outputs':align_output,
                'crops':{'classification':classify_crop,'exemplar':exemplar,'search':search,'align':align_crop,'rebuilt_exemplar':rebuilt}}
        self.history.append(result);return result
    def track(self,gray):
        from .alignment import roi_from_points_and_roll
        if self.state is None:raise RuntimeError('start before track')
        state=self.state;roll=state['roll_degrees']
        search,track_output,record=self._regress(gray,state['roi_ltrb'],roll)
        box=record['roi_ltrb'];comparison=record['alignment_box'];frozen=False
        #1009fda3c: native bypasses this IoU-freeze branch when bilateral=true.
        if not self.use_bilateral_smooth and _pair_iou(state['comparison_box'],comparison)>F(self.iou_threshold):
            box=state['cached_roi'].copy();comparison=state['comparison_box'].copy();frozen=True
        else:state['cached_roi']=box.copy();state['comparison_box']=comparison.copy()
        crop_roll=roll;points,align_crop,align_output=self._align(gray,box,roll)
        state['roi_ltrb']=record['roi_ltrb'].copy()
        rebuilt=None;estimated_roll=None
        #1009fdf10..fe2b8: derive the new ROI every accepted track, but retain
        #old crop roll unless the fitted angle moves by at least0.5 degrees.
        if F(np.asarray(align_output['face_score']).ravel()[0])>self.quality_threshold:
            selected=points[:len(self.mean_pose)]
            estimated_roll,affine=self.roll_estimator(selected,self.mean_pose)
            refined_box,bounds=roi_from_points_and_roll(selected,estimated_roll)
            if abs(F(roll-estimated_roll))>=self.roll_update_threshold:roll=F(estimated_roll)
            rebuilt,_=self._initialize(gray,refined_box,roll)
            state['roi_ltrb']=refined_box.copy();state['roll_degrees']=roll
            state['cached_roi']=refined_box.copy();state['comparison_box']=bounds.copy()
        result={'points106':points,'crop_roi':box,'crop_roll':crop_roll,'track_record':record,
                'iou_frozen':frozen,'next_state':dict(state),'align_outputs':align_output,
                'estimated_roll':estimated_roll,'crops':{'search':search,'align':align_crop,'rebuilt_exemplar':rebuilt}}
        self.history.append(result);return result
