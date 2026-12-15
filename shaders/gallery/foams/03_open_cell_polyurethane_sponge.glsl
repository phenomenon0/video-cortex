#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Hash & Noise Utilities
// -----------------------------------------------------------------------------
vec3 hash33(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash33(i + vec3(0.0, 0.0, 0.0)).x;
    float n100 = hash33(i + vec3(1.0, 0.0, 0.0)).x;
    float n010 = hash33(i + vec3(0.0, 1.0, 0.0)).x;
    float n110 = hash33(i + vec3(1.0, 1.0, 0.0)).x;
    float n001 = hash33(i + vec3(0.0, 0.0, 1.0)).x;
    float n101 = hash33(i + vec3(1.0, 0.0, 1.0)).x;
    float n011 = hash33(i + vec3(0.0, 1.0, 1.0)).x;
    float n111 = hash33(i + vec3(1.0, 1.0, 1.0)).x;
    return mix(
        mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
        mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
        f.z
    );
}

// -----------------------------------------------------------------------------
// Sponge Geometry Parameters
// -----------------------------------------------------------------------------
const vec3 BOX_HALF = vec3(1.12, 0.56, 0.76);
const vec3 BOX_CENTER = vec3(0.0, 0.56, 0.0);

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// Open-cell polyurethane sponge | foams/lib/03_open_cell_polyurethane_sponge.glsl
// Original credits in credit.md and THIRD_PARTY_NOTICES.md: Hoskins hash,
// Quilez box and tetrahedral normals, Narkowicz filmic curve, Worley cells.
float scale,k;
float cut(vec3 p){vec3 q=p-BOX_CENTER;
    vec3 drag=.0035*sin(9.*q.yzx+4.*q.zxy)+.0018*sin(29.*q.zxy-18.*q.yzx);
    return sdRoundBox(q+drag*smoothstep(0.,.12,p.y),BOX_HALF,.047);}

// Three or more bubble influences must overlap for the polymer to remain.
// Incrementally accumulate elementary symmetric polynomials of Gaussian
// weights. No nearest-site switching at a border or at a four-way node.
float foam(vec3 p){
    float box=cut(p);
    if(box>.7/scale)return box;
    vec3 x=p*vec3(1.,.91,1.)*scale+vec3(2.3,4.4,.65);
    x+=.12*sin(x.zxy*1.69+.7*sin(x.yzx))+.18*sin(x.yzx*1.14+.75*sin(x.zxy*.68));
    vec3 base=floor(x),f=x-base;
    float a=0.,b=0.,c=0.;
    for(int i=0;i<27;i++){
        vec3 g=vec3(i%3,(i/3)%3,i/9)-1.;
        vec3 r=g+.18+.64*hash33(base+g)-f;
        float d=dot(r,r);
        if(d<1.65){
            float w=exp2(k*(.45-d));
            c+=b*w;
            b+=a*w;
            a+=w;
        }
    }
    float drain=.009+.003*sin(x.y*.44+x.z*.34)*sin(.33*x.x-.41*x.z);
    float field=log2(max(drain*a*a*a,1e-32)/max(c,1e-32))/(3.7*k);
    return max(box,field/scale);
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(1.,-1.);
    float h=.011/scale;
    vec3 n=e.xyy*foam(p+e.xyy*h)+e.yyx*foam(p+e.yyx*h)
          +e.yxy*foam(p+e.yxy*h)+e.xxx*foam(p+e.xxx*h);
    return n*inversesqrt(max(1.e-16,dot(n,n)));
}
float visibility(vec3 p,vec3 l){
    float s=1.,t=.06;
    for(int i=0;i<18;i++){
        vec3 q=p+l*t/scale;
        if(cut(q)>.04/scale)break;
        float h=foam(q)*scale;
        s=min(s,4.*h/t);
        if(s<.01)break;
        t+=max(.047,h);
    }
    return clamp(s,0.,1.);
}
float foot(vec2 q){
    vec2 d=abs(q)-BOX_HALF.xz+.05;
    return length(max(d,0.))+min(max(d.x,d.y),0.)-.05;
}
vec3 bench(vec3 p,vec3 l){
    float d=foot(p.xz);
    float ambient=.21+.79*smoothstep(-.15,.44,d);
    float s=1.;
    for(int i=0;i<32;i++){
        float h=(float(i)+.35)*.035;
        float e=foot(p.xz+h*l.xz/l.y);
        s=min(s,smoothstep(-.4,.55,e/(.04+h)));
    }
    // Resolve local shadowing from severed ligaments close to the plate.
    if(d<.6/scale){
        float contact=1.;
        for(int j=1;j<6;j++){
            float r=float(j)*.062;
            float gap=foam(p+vec3(0.,r/scale,0.))*scale;
            contact=min(contact,smoothstep(-.02,.06+.32*r,gap));
        }
        ambient*=.39+.61*contact;
    }
    float grain=.86+.14*noise3(p*6.)+.09*noise3(p*110.)+.06*hash12(floor(p.xz*410.));
    return vec3(.085,.126,.152)*grain*ambient*(.25+.85*s)*(.17+.83*exp(-.19*dot(p,p)));
}
vec3 render(vec2 uv,vec3 l){
    bool detail=uCamMode==1;
    vec3 target=detail?vec3(-.47,.88,.69):vec3(0.,.42,0.);
    vec3 eye=normalize(vec3(-.54,.53,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 ro=target+eye*6.;
    vec3 rd=normalize(-6.*eye+(right*uv.x+cross(eye,right)*uv.y)*(detail?.40:2.54));
    vec3 a=(BOX_CENTER-ro)/rd,b=(BOX_HALF+.007)/abs(rd);
    vec3 lo=a-b,hi=a+b;
    float t=max(lo.x,max(lo.y,lo.z)),end=min(hi.x,min(hi.y,hi.z));
    vec3 p;
    bool hit=false;
    float last=t;
    for(int i=0;i<240;i++){
        if(t>end)break;
        p=ro+rd*t;
        float h=foam(p);
        if(h<.003/scale){
            if(h<0.){
                for(int j=0;j<5;j++){
                    float mid=.5*(last+t);
                    if(foam(ro+mid*rd)>0.)last=mid;else t=mid;
                }
                p=ro+t*rd;
            }
            hit=true;
            break;
        }
        last=t;
        t+=h*.70;
    }
    // Very long open channels lie below the useful optical depth.
    if(!hit && t<=end)return vec3(.017,.007,.0016);
    if(!hit)return bench(ro-rd*ro.y/rd.y,l);
    vec3 n=normalAt(p);
    float depth=max(0.,-cut(p)*scale);
    float tip=1.-smoothstep(.005,.04,depth);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float r=.048*float(i*i);
        ao-=.17*(1.-clamp(foam(p+n*r/scale)*scale/r,0.,1.));
    }
    float sky=exp(-1.65*depth)*ao*(.32+.68*smoothstep(0.,.17,p.y));
    float light=visibility(p+n*.022/scale,l);
    float height=smoothstep(0.,.08,p.y);
    light*=.55+.45*height;
    float diffuse=clamp(.32+.68*dot(n,l),0.,1.);
    float shine=pow(max(0.,dot(n,normalize(l-rd))),36.);
    vec3 cell=p*scale;
    float grain=.65*noise3(cell*30.)+.35*noise3(cell*85.);
    float bleaching=noise3(cell*.34);
    float surface=exp(-depth*1.17);
    vec3 wall=normalize(sign(p-BOX_CENTER)*exp(30.*(abs(p-BOX_CENTER)-BOX_HALF))+vec3(.000001));
    float wrap=clamp(.47+.53*dot(wall,l),0.,1.);
    float down=clamp(.52+.48*wall.y,0.,1.);
    vec3 dye=mix(vec3(1.,.58,.07),vec3(1.,.72,.25),.29*tip+.15*grain+.24*bleaching);
    vec3 bounce=vec3(1.,.54,.105)*(.021+(.078+.23*down)*sky)*(.84+.26*n.y);
    vec3 direct=dye*light*(diffuse*.86+.05)*ao*(.28+.72*wrap);
    vec3 rim=vec3(1.,.77,.41)*sky*max(0.,dot(n,normalize(vec3(.8,.3,-.7))))*.25;
    // Broad forward scattering in the thin polymer near a lit edge.
    vec3 scatter=vec3(1.,.65,.105)*surface*(.19+.81*wrap*wrap)*(.11+.45*down)*ao*(.5+.5*height);
    return (bounce+direct+rim*.55+scatter+.18*shine*light*(1.-.8*tip))*(.74+.48*grain);
}
void main(){
    scale=mix(26.,7.5,clamp(uOpen,0.,1.));
    k=mix(24.,30.,clamp(uOpen,0.,1.));
    float phase=6.28318530718*fract(uTime/3.);
    vec3 l=normalize(vec3(1.35*cos(phase),.95+.28*sin(phase),-.04+.86*sin(phase)));
    if(uLightMode==2)l=normalize(vec3(1.,.18,.23+.25*cos(phase)));
    if(uLightMode==3)l=normalize(vec3(.52*cos(phase),.7,-1.));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 du=vec2(.36,.13)/uResolution.y;
    vec2 dv=vec2(-du.y,du.x);
    vec3 c=.25*(render(uv+du,l)+render(uv-du,l)+render(uv+dv,l)+render(uv-dv,l));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(.002+.94*c,vec3(1./2.2)),1.);
}
