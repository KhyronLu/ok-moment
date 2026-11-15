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

from .arithmetic import reciprocal_affine as _reciprocal_neon4


def context_geometry(box, *, context_amount=.5, exemplar_size=63, search_size=95):
    b=np.asarray(box,dtype=np.int32)
    if b.shape!=(4,) or np.any(b[2:]<=b[:2]):raise ValueError('invalid box')
    w,h=(b[2:]-b[:2]).astype(np.float32)
    cx=F(F(b[0])+F(w*F(.5)));cy=F(F(b[1])+F(h*F(.5)))
    pad=F(F(context_amount)*F(w+h))
    side=F(np.sqrt(F(F(w+pad)*F(h+pad))))
    z=int(float(side)+.5);z+=(~z)&1
    scale=F(F(exemplar_size)/F(z))
    margin=F(F(F(search_size-exemplar_size)*F(.5))/scale)
    side=F(F(z)+F(margin+margin));x=int(float(side)+.5);x+=(~x)&1
    return {'center':np.array([cx,cy],dtype='f4'),'size_wh':np.array([w,h],dtype='f4'),
            'exemplar_source_size':z,'search_source_size':x,'scale_z':scale}


def crop_transform_center(center, source_size, target_size, roll_degrees):
    c=_array(center,(2,));scale=F(F(target_size)/F(source_size))
    m=_rotation_native(c,roll_degrees,scale)
    m[0,2]=F(F(F(target_size//2)-c[0])+m[0,2]);m[1,2]=F(F(F(target_size//2)-c[1])+m[1,2])
    return CropTransform(m,invert_3x3_native(m),target_size,(),float(F(roll_degrees)),0.)


def warp_gray_nearest_u8(gray,tr):
    g=np.asarray(gray)
    if g.ndim!=2 or g.dtype!=np.uint8:raise ValueError('expected GRAY8')
    m=tr.crop_to_image;n=tr.size;H,W=g.shape
    if np.any(m[2,:2]!=0):raise NotImplementedError('projective denominator varies')
    reciprocal=_reciprocal_neon4(m[2,2]);out=np.full((n,n),127,dtype='u1')
    for by in range(0,n,32):
        for bx in range(0,n,32):
            rows=np.arange(by,min(by+32,n),dtype='f4')[:,None];cols=np.arange(min(32,n-bx),dtype='f4')[None]
            x=F(F(F(F(F(bx)*m[0,0])+F(rows*m[0,1]))+m[0,2])+F(cols*m[0,0]))
            y=F(F(F(F(F(bx)*m[1,0])+F(rows*m[1,1]))+m[1,2])+F(cols*m[1,0]))
            # Full four-lane groups use FRECPE+two refinement steps; scalar tail
            # uses FDIV. Width63/95 has three scalar samples at final tile edge.
            count=cols.shape[1];vector_count=count//4*4
            if vector_count:
                x[:,:vector_count]=F(x[:,:vector_count]*reciprocal);y[:,:vector_count]=F(y[:,:vector_count]*reciprocal)
            if vector_count<count:
                x[:,vector_count:]=F(x[:,vector_count:]/m[2,2]);y[:,vector_count:]=F(y[:,vector_count:]/m[2,2])
            ix=np.trunc(F(x+F(.5))).astype(np.int32);iy=np.trunc(F(y+F(.5))).astype(np.int32)
            ok=(ix>=0)&(ix<W)&(iy>=0)&(iy<H)
            out[by:by+len(rows),bx:bx+cols.shape[1]]=np.where(ok,g[np.clip(iy,0,H-1),np.clip(ix,0,W-1)],127)
    return out


def template_input(gray,box,roll_degrees,*,kind='initialize',exemplar_size=63,search_size=95):
    geo=context_geometry(box,exemplar_size=exemplar_size,search_size=search_size)
    if kind=='initialize':n=exemplar_size;s=geo['exemplar_source_size']
    elif kind=='track':n=search_size;s=geo['search_source_size']
    else:raise ValueError('kind must initialize or track')
    tr=crop_transform_center(geo['center'],s,n,roll_degrees)
    u8=warp_gray_nearest_u8(gray,tr)
    return {'tensor':u8.astype(np.float32)[None,None],'crop_u8':u8,'transform':tr,'geometry':geo}

