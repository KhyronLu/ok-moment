"""Recovered Face106 TrackPose arithmetic, independent of Runner and SDK execution.

Evidence: adjacent function-*.asm files, fixed Runner SHA in observed-abi.json.
Only GRAY8, square model input, bilinear constant127-border crop is implemented.
This is the alignment arithmetic stage, not a detector or licensed SDK binding.
No claim of SDK numerical equality until native crop/output fixtures are compared.
"""
from dataclasses import dataclass
import math
import numpy as np
from .arithmetic import reciprocal_affine as _reciprocal_neon4

F = np.float32


def _array(value, shape=None):
    a = np.asarray(value, dtype=np.float32)
    if shape is not None and a.shape != shape:
        raise ValueError(f"expected {shape}, got {a.shape}")
    if not np.isfinite(a).all():
        raise ValueError("non-finite input")
    return a


def eye_distance106(points):
    """100a16e88: float32 Euclidean distance of zero-based points 104/105."""
    p = _array(points, (106, 2))
    d = np.abs(p[104] - p[105])
    return F(np.sqrt(F(F(d[0] * d[0]) + F(d[1] * d[1]))))


def invert_3x3_native(matrix):
    """Explicit scalar-F32 cofactor order in 1009a1708..1009a17f0."""
    a,b,c,d,e,f,g,h,i = _array(matrix, (3,3)).ravel()
    A=F(F(e*i)-F(f*h)); B=F(F(c*h)-F(b*i)); C=F(F(b*f)-F(c*e))
    det=F(F(a*A)+F(F(g*C)+F(d*B)))
    if det == 0:
        raise ValueError("singular crop matrix")
    q=F(F(1)/det)
    return np.array([
        F(A*q),F(B*q),F(C*q),
        F(F(F(f*g)-F(d*i))*q), F(F(F(a*i)-F(c*g))*q), F(F(F(c*d)-F(a*f))*q),
        F(F(F(d*h)-F(e*g))*q), F(F(F(b*g)-F(a*h))*q), F(F(F(a*e)-F(b*d))*q),
    ],dtype=np.float32).reshape(3,3)


@dataclass(frozen=True)
class CropTransform:
    image_to_crop: np.ndarray
    crop_to_image: np.ndarray
    size: int
    box_ltrb: tuple
    roll_degrees: float
    crop_ratio: float

    def native_record(self):
        """1009a15a8 x7: first inverse36B then forward36B (72B total)."""
        return np.stack((self.crop_to_image,self.image_to_crop)).astype('<f4').tobytes()


def crop_transform(box_ltrb, roll_degrees, *, size, crop_ratio=0.1):
    """1009a1644..17f4 + 100dfecd0; box int32, roll float32 degrees.

    Caller owns proposal/TrackPose box and roll selection. Does not infer roll
    from the final landmarks. Returns both directions, preserving F32 rounding.
    """
    raw=np.asarray(box_ltrb)
    if raw.shape != (4,) or not np.isfinite(raw).all() or np.any(raw != np.trunc(raw)):
        raise ValueError("box must be four integral L,T,R,B values")
    if np.any(raw < -2147483648) or np.any(raw > 2147483647):
        raise ValueError("box outside int32")
    l,t,r,b=map(int,raw)
    if not isinstance(size,int) or size<=0 or size>32768:
        raise ValueError("invalid square model size")
    w=r-l; h=b-t
    if min(w,h)<=0 or max(w,h)>2147483647:
        raise ValueError("invalid proposal box")
    if abs(l+r)>2147483647 or abs(t+b)>2147483647:
        raise ValueError("box center int32 overflow is outside supported domain")
    cx=F(F(l+r)*F(.5)); cy=F(F(t+b)*F(.5))
    padding=F(crop_ratio); roll=F(roll_degrees)
    if not np.isfinite(padding) or not np.isfinite(roll) or padding<0:
        raise ValueError("invalid padding or roll")
    scale=F(F(size)/F(F(max(w,h))*F(F(padding+padding)+F(1))))
    # Native: convert roll to double, multiply pi, divide180, round to float,
    # convert back to double before the shared sin/cos helper.
    radians=F(float(roll)*math.pi/180.0)
    alpha=math.cos(float(radians))*float(scale)
    beta=math.sin(float(radians))*float(scale)
    # 100dfecd0 computes translations in double, then stores float.
    tx=F((1.0-alpha)*float(cx)-beta*float(cy))
    ty=F(beta*float(cx)+(1.0-alpha)*float(cy))
    m=np.array([[F(alpha),F(beta),tx],[-F(beta),F(alpha),ty],[0,0,1]],dtype=np.float32)
    half=F(size//2)
    m[0,2]=F(F(half-cx)+m[0,2])
    m[1,2]=F(F(half-cy)+m[1,2])
    return CropTransform(m,invert_3x3_native(m),size,(l,t,r,b),float(roll),float(padding))


def warp_gray_bilinear_u8(gray, transform):
    """100991dc4 GRAY8 branch: 32x32 tiles, trunc coordinates, border127.

    Sampling uses integer pixel coordinates (no .5 offset). Each interpolated
    value is truncated to int and stored as uint8 before normalization.
    Destination x dimensions divisible by4 avoid the native scalar-tail path;
    the shipped 112x112 model satisfies this. Reciprocal estimate on a general
    projective denominator varying with position is unsupported. A constant
    denominator uses the original ARM reciprocal estimate/refinement sequence.
    """
    g=np.asarray(gray)
    if g.ndim!=2 or g.dtype!=np.uint8 or min(g.shape)<2:
        raise ValueError("expected GRAY8 HxW, dimensions>=2")
    n=transform.size; m=_array(transform.crop_to_image,(3,3))
    if n%4 or np.any(m[2,:2]!=0):
        raise NotImplementedError("only affine crop and size divisible by4 are recovered")
    reciprocal=_reciprocal_neon4(m[2,2]);out=np.full((n,n),127,dtype=np.uint8); H,W=g.shape
    for by in range(0,n,32):
        for bx in range(0,n,32):
            rows=np.arange(by,min(by+32,n),dtype=np.float32)[:,None]
            cols=np.arange(min(32,n-bx),dtype=np.float32)[None,:]
            base_x=F(F(F(F(bx)*m[0,0])+F(rows*m[0,1]))+m[0,2])
            base_y=F(F(F(F(bx)*m[1,0])+F(rows*m[1,1]))+m[1,2])
            x=F(base_x+F(cols*m[0,0])); y=F(base_y+F(cols*m[1,0]))
            x=F(x*reciprocal);y=F(y*reciprocal)
            ix=np.trunc(x).astype(np.int32); iy=np.trunc(y).astype(np.int32)
            valid=(ix>=0)&(ix+1<W)&(iy>=0)&(iy+1<H)
            dx=F(x-ix.astype(np.float32)); dy=F(y-iy.astype(np.float32))
            xx=np.clip(ix,0,W-2); yy=np.clip(iy,0,H-2)
            ax=F(F(1)-dx); ay=F(F(1)-dy)
            w00=F(ax*ay); w10=F(dx*ay); w01=F(ax*dy); w11=F(dx*dy)
            # Four products, and left-associated three additions, without FMA.
            v=F(F(w00*g[yy,xx].astype(np.float32))+F(w10*g[yy,xx+1].astype(np.float32)))
            v=F(F(w01*g[yy+1,xx].astype(np.float32))+v)
            v=F(F(w11*g[yy+1,xx+1].astype(np.float32))+v)
            vals=(np.trunc(v).astype(np.int32)&255).astype(np.uint8)
            out[by:by+rows.shape[0],bx:bx+cols.shape[1]]=np.where(valid,vals,127)
    return out


def _neon_sum_aligned(values, *, squared=False):
    """Two 4-lane accumulators + pairwise reduction, 100bb9094/100bb92e4.

    Shipped112² and192² fit aligned paths exactly. Fail closed for other lengths.
    """
    x=np.asarray(values,dtype=np.float32).ravel()
    if x.size<8 or x.size%8:
        raise NotImplementedError("only sample counts divisible by8 are recovered")
    if squared:x=F(x*x)
    a=x[:4].copy();b=x[4:8].copy()
    for i in range(8,x.size,8):
        a=F(a+x[i:i+4]);b=F(b+x[i+4:i+8])
    v=F(b+a)
    return F(F(v[0]+v[1])+F(v[2]+v[3]))


def normalize_zscore_native(patch_u8):
    """100bb9048: (x-mean)/(sqrt(sum((x-mean)^2)/(N-1))+1e-6).

    Native crop malloc is16-byte aligned; matching its F32 reduction order here
    avoids NumPy's different pairwise summation. Returns tensor1x1xHxW and stats.
    """
    p=np.asarray(patch_u8)
    if p.ndim!=2 or p.dtype!=np.uint8:
        raise ValueError("expected 2D uint8 crop")
    x=p.astype(np.float32);N=x.size
    mean=F(_neon_sum_aligned(x)/F(N))
    centered=F(x-mean)
    ss=_neon_sum_aligned(centered,squared=True)
    std=F(np.sqrt(F(ss/F(N-1))))
    denom=F(std+F(1e-6))
    tensor=F(centered/denom)[None,None]
    return tensor,{'mean':float(mean),'sample_std':float(std),'denominator':float(denom)}


def preprocess106(gray, box_ltrb, roll_degrees, *, size, crop_ratio=0.1):
    """Shipped face_align.model default preprocessing, gray supplied; size explicit.

    Earlier full-image RGBA->gray, scale/RPN/NMS and TrackPose roll are caller-
    owned. Returns tensor, transform, u8 crop and normalization diagnostics.
    """
    tr=crop_transform(box_ltrb,roll_degrees,size=size,crop_ratio=crop_ratio)
    patch=warp_gray_bilinear_u8(gray,tr)
    tensor,stats=normalize_zscore_native(patch)
    return {'tensor':tensor,'transform':tr,'crop_u8':patch,'normalization':stats}


def transform_points_native(points, matrix):
    """100a062c0, scalar/SIMD identical F32 expression order; score preserved."""
    p=_array(points)
    if p.ndim!=2 or p.shape[1] not in (2,3):
        raise ValueError("expected Nx2 or Nx3 points")
    m=_array(matrix,(3,3));x=p[:,0];y=p[:,1]
    den=F(m[2,2]+F(F(x*m[2,0])+F(y*m[2,1])))
    if np.any(den==0):raise ValueError("zero projective denominator")
    result=p.copy()
    result[:,0]=F(F(m[0,2]+F(F(x*m[0,0])+F(y*m[0,1])))/den)
    result[:,1]=F(F(m[1,2]+F(F(x*m[1,0])+F(y*m[1,1])))/den)
    return result


def postprocess106(result, transform):
    """The result head is copied as xy pairs, then inverse-crop transformed.
    Advanced282 output retains first106 in the public600B face record.

    No mean-template addition or coordinate rescaling occurs in100a09e6c's
    copied result-head path /100a062c0. Face score and occlusion heads are kept
    separate. Later SDK tracker smoothing/packing is not implemented here.
    """
    p=_array(result)
    if p.size not in (212,564):
        raise ValueError("expected212(base106) or564(advanced282) result-head values")
    # 100ec9590..100ec974c copies the first106 triples into face+0x14.
    return transform_points_native(p.reshape(-1,2),transform.crop_to_image)[:106].copy()


def _rotation_native(center, degrees, scale=1.0):
    """Shared100dfecd0 matrix construction, without crop translation."""
    cx,cy=_array(center,(2,));angle=F(float(F(degrees))*math.pi/180.0)
    alpha=math.cos(float(angle))*float(F(scale));beta=math.sin(float(angle))*float(F(scale))
    return np.array([[F(alpha),F(beta),F((1-alpha)*float(cx)-beta*float(cy))],
                     [-F(beta),F(alpha),F(beta*float(cx)+(1-alpha)*float(cy))],
                     [0,0,1]],dtype=np.float32)



def _rounded_bounds(points):
    """1009fd3ec/1009fd47c: truncate(min/max +float32(.5))."""
    p=_array(points);v=np.concatenate((p.min(axis=0),p.max(axis=0)))
    return np.trunc(F(v+F(.5))).astype(np.int32)


def affine_roll_candidate(points, mean_pose):
    """1009fed7c→100dfe140 mathematics, NumPy SVD numerical candidate.

    Native uses its own float32 six-column SVD. NumPy's least-squares solver is
    mathematically equivalent but NOT its exact reduction/QR/Jacobi kernel.
    Caller must retain this numerical-status distinction when validating output.
    """
    p=_array(points);q=_array(mean_pose)
    if p.shape!=q.shape or p.ndim!=2 or p.shape[1]!=2 or len(p)<3:
        raise ValueError('need corresponding Nx2 points, N>=3')
    n=len(p);A=np.zeros((2*n,6),dtype=np.float32)
    A[:n,:2]=p;A[:n,2]=1;A[n:,3:5]=p;A[n:,5]=1
    rhs=np.concatenate((q[:,0],q[:,1]))
    solution=np.linalg.lstsq(A,rhs,rcond=None)[0].astype(np.float32)
    alpha,beta=solution[:2]
    roll=F(math.atan(float(F(beta/alpha))))
    roll=F(float(F(roll*F(180)))/math.pi)
    if alpha<0:
        if beta>0:roll=F(roll+F(180))
        elif beta<0:roll=F(roll-F(180))
    return roll,solution.reshape(2,3)


def roi_from_points_and_roll(points, roll_degrees):
    """1009fd28c bounds+1009feebc rotation+1009ff0a8 rectangle mapping.

    SVD/roll supplied explicitly so callers can compare bbox logic separately.
    Uses firstN points already selected by model mean_pose length (current106).
    Returns crop ROI and rounded unrotated landmark bbox.
    """
    p=_array(points);box=_rounded_bounds(p)
    center=F((box[:2].astype(np.float32)+box[2:].astype(np.float32))*F(.5))
    rotated=transform_points_native(p,_rotation_native(center,roll_degrees))
    rb=_rounded_bounds(rotated)
    rcenter=F((rb[:2].astype(np.float32)+rb[2:].astype(np.float32))*F(.5))
    # In1009ff0a8 only the center is transformed back; dimensions preserved.
    c=transform_points_native(rcenter[None],_rotation_native(center,-F(roll_degrees)))[0]
    radius=F((rb[2:]-rb[:2]).astype(np.float32)*F(.5))
    roi=np.trunc(F(np.concatenate((F(c-radius),F(radius+c)))+F(.5))).astype(np.int32)
    return roi,box


def next_roi_candidate(points, mean_pose):
    """Recovered next-iteration controller with explicitly non-exact SVD kernel."""
    q=_array(mean_pose);p=_array(points)
    if p.ndim!=2 or p.shape[1]!=2 or len(p)<len(q):raise ValueError('insufficient points')
    selected=p[:len(q)]
    roll,affine=affine_roll_candidate(selected,q)
    roi,box=roi_from_points_and_roll(selected,roll)
    return {'roi_ltrb':roi,'roll_degrees':roll,'landmark_bounds':box,'affine':affine,
            'numerical_status':'candidate: native F32 SVD not reproduced'}
