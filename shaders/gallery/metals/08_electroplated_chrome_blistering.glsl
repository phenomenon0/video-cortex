#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Electroplated chrome blistering | vintage bumper
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-08-electroplated-chrome-blistering
// Hoskins hash, Quilez distance primitives and tetrahedral normal,
// Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float bell(float x){return exp(-x*x);}
float spot(vec2 x){return exp(-dot(x,x));}
float opening, sweep, tilt;
float wrap(float x){return .155*x*x+.85*sq(max(abs(x)-1.06,0.));}
float crown(float y){
    return .256-.86*y*y+.012*bell((y-.015)*22.)-.007*bell((y-.173)*76.)+.009*bell((y+.203)*34.);
}
// Jittered adhesion defects. Test neighbours across the cell boundaries.
float caps(vec2 p){
    vec2 id=floor(p),f=p-id;
    float h=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j);
        vec2 r=g+.09+.82*hash22(id+g)-f;
        float size=hash12(id+g+13.21);
        float rad=.104+.36*size*size;
        float b=max(0.,1.-dot(r,r)/(rad*rad));
        h=max(h,b*b*rad);
    }
    return h;
}
// Plating displacement, fracture margin, activity and rim lift.
vec4 skin(vec2 p){
    vec2 w=p+.066*(vec2(fbm2(p*9.),fbm2(p*9.+35.))-.47);
    float bolt=length(vec2(abs(p.x)-.76,p.y-.015));
    float z=spot((w-vec2(.49,-.049))*vec2(4.,8.))
           +.91*spot((w-vec2(-.55,-.154))*vec2(3.,12.))
           +.74*spot((w-vec2(1.03,.108))*vec2(7.,11.))
           +.81*bell((bolt-.092)*12.)*(p.x>0.?1.:.55)
           +.56*bell((w.y+.216)*23.)*vnoise2(p*7.);
    z=sat(z+.52*(fbm2(p*15.+6.)-.51))*smoothstep(.09,.114,bolt)
      *(1.-smoothstep(.227,.273,abs(p.y)))*(1.-smoothstep(1.22,1.37,abs(p.x)));
    float a=smoothstep(.12,.76,z);
    if(a<.0001)return vec4(0.,1.,0.,0.);
    vec2 q=mix(p,w,.49);
    float b=caps(q*9.7+2.63),m=caps(q*22.6-5.4),s=caps(p*56.);
    float h=a*(b*.023+m*.009+s*.003)*(1.+.22*opening);
    float tear=1.005-.36*opening-(.85*z+.89*b+.59*m+.21*s+.49*(fbm2(p*81.)-.47));
    float lip=.0038*(1.+opening)*bell(tear*8.)*a;
    return vec4(h+lip,tear,a,lip);
}
vec2 scene(vec3 p){
    float y=p.y-.36, z=p.z+wrap(p.x);
    float f=z-crown(y);
    vec3 q=vec3(abs(p.x)-.76,y-.015,z-.268);
    float r=length(q.xy);
    // Rolled top and bottom edges with a rounded return at either end.
    vec3 d=vec3(abs(p.x)-1.35,abs(y)-.214,max(f,-z-.13)+.089);
    float body=length(max(d,0.))+min(max(max(d.x,d.y),d.z),0.)-.089;
    vec2 ring=vec2(r-.086,abs(q.z+.012)-.023);
    float washer=length(max(ring,0.))+min(max(ring.x,ring.y),0.)-.004;
    float cap=max(length(vec3(q.xy,(q.z-.012)*1.62))-.077,.013-q.z);
    vec2 hit=vec2(body,0.);
    if(abs(f)<.046 && abs(y)<.276 && abs(p.x)<1.39 && r>.09){
        vec4 a=skin(p.xy-vec2(0,.36));
        // Undercut the raised lip. The bonded region resumes beyond the tear.
        float underside=a.x-.0016-.04*smoothstep(.0,.18,a.y);
        float plate=max(max(body-a.x,underside-body),-a.y*.021);
        float pit=body+.0013+.0017*a.z;
        hit=plate<pit?vec2(plate,0.):vec2(pit,1.);
    }else if(f>=.046)hit.x=min(hit.x,f-.027);
    if(washer<hit.x)hit=vec2(washer,2.);
    if(cap<hit.x)hit=vec2(cap,3.);
    float pad=sdBox(vec3(abs(p.x)-.78,p.y-.0285,p.z+.071),vec3(.115,.0215,.029))-.007;
    if(pad<hit.x)hit=vec2(pad,4.);
    return hit;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=uCamMode==1?.00042:.00093;
    return normalize(k.xyy*scene(p+k.xyy*e).x+k.yyx*scene(p+k.yyx*e).x+
                     k.yxy*scene(p+k.yxy*e).x+k.xxx*scene(p+k.xxx*e).x);
}
vec3 room(vec3 r,vec3 p,float b){
    vec3 v=normalize(r+.32*vec3(p.x,p.y-.36,p.z));
    float y=v.y+.09*v.x;
    vec3 c=mix(vec3(.069,.077,.088),vec3(.21,.285,.38),smoothstep(-.13,.72,y));
    c*=1.-.90*bell((y+.076)/(.195+b));
    c+=vec3(.31,.273,.232)*bell((y+.41)/.16)*bell((v.x-.21)/.65);
    float k=sweep+(uLightMode==2?-.68:0.);
    float x=v.x-k*v.z+.18*v.y;
    float lamp=(1.-smoothstep(.09-b,.16+b,abs(x)))*smoothstep(-.49,.41,y)*smoothstep(.02,.3,v.z);
    c+=vec3(2.9,2.59,2.12)*lamp*(uLightMode==3?.12:1.);
    c+=vec3(1.38,1.66,2.)*bell((y-.49-tilt)/(.089+b))*smoothstep(-.64,.55,v.x);
    c+=vec3(1.85,1.92,2.)*(1.-smoothstep(.17-b,.23+b,abs(v.z+.12)))*smoothstep(.41,.87,y);
    c+=vec3(1.5,1.22,.88)*bell((y-.22)/(.055+b))*smoothstep(.38,.92,-v.x);
    if(uLightMode==3)c=c*.52+vec3(3.)*smoothstep(.1,.74,-v.z)*smoothstep(.0,.52,v.y);
    return c;
}
vec3 bench(vec3 p){
    vec2 uv=p.xz;
    float grain=fbm2(uv*5.)+.28*vnoise2(uv*190.);
    float score=bell((vnoise2(vec2(uv.x*5.,(uv.y+.27*uv.x)*270.))-.96)*17.);
    float edge=length(max(abs(vec2(p.x,p.z+wrap(p.x)-.02))-vec2(1.34,.12),0.));
    float foot=length(max(abs(vec2(abs(p.x)-.78,p.z+.071))-vec2(.119,.036),0.));
    float shadow=(1.-.86*exp(-edge*7.))*(1.-.89*exp(-foot*38.));
    float pool=spot((uv+vec2(.65,.56))*vec2(.52,.78));
    return vec3(.084,.106,.124)*(.28+pool*1.55)*(.69+.48*grain+.16*score)*shadow;
}
vec3 render(vec2 pixel){
    bool macro=uCamMode==1;
    vec3 ta=macro?vec3(.598,.343,.197):vec3(.225,.337,-.09);
    vec3 ro=ta+(macro?vec3(.58,.295,1.19):vec3(2.43,1.87,3.92));
    vec3 fw=normalize(ta-ro),rt=normalize(cross(fw,vec3(0,1,0))),up=cross(rt,fw);
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    vec3 rd=normalize(fw+(rt*uv.x+up*uv.y)*(macro?.418:.465));
    float ground=-ro.y/min(-.0001,rd.y);
    float prev=0.; float t=max(0.,(ro.z-.385)/(-rd.z));
    vec2 hit;
    bool found=false;
    for(int i=0;i<155;i++){
        vec3 pt=ro+t*rd;
        if(t>ground || pt.z<-.8)break;
        hit=scene(pt);
        if(hit.x<.00014){
            if(hit.x<0.){
                for(int j=0;j<5;j++){
                    float mid=.5*(prev+t);
                    if(scene(ro+mid*rd).x<0.)t=mid;else prev=mid;
                }
                hit=scene(ro+t*rd);
            }
            found=true;break;
        }
        prev=t;
        t+=hit.x*(hit.x<.04?.43:.61);
    }
    if(!found)return bench(ro+rd*ground);
    vec3 p=ro+t*rd,n=normalAt(p);
    vec2 uvp=p.xy-vec2(0,.36);
    vec4 a=skin(uvp);
    if(hit.y>1.5||p.z+wrap(p.x)<.12)a=vec4(0.,1.,0.,0.);
    vec2 polish=uvp+vec2(.23,-.48)*p.z;
    float grain=vnoise2(polish*537.);
    float scuff=vnoise2(vec2(polish.x*13.,polish.y*390.+polish.x*9.));
    vec2 buff=vec2(fbm2(polish*31.),fbm2(polish*31.+11.))-.47;
    n=normalize(n+vec3(buff*(.025+.115*a.z)+vec2(0,.016*(scuff-.5)),0));
    vec3 L=normalize(vec3(sweep,.85,uLightMode==3?-.93:.86));
    float key=max(0.,dot(n,L));
    if(hit.y==4.)return vec3(.012,.013,.015)*(.46+key);
    float seam=length(vec2(abs(p.x)-.76,uvp.y-.015));
    float ao=1.-.68*exp(-max(0.,seam-.09)*90.)*float(hit.y<1.5);
    ao*=.35+.65*smoothstep(.04,.24,p.y);
    float haze=.025+.053*a.z+.024*grain;
    vec3 R=reflect(rd,n);
    vec3 c=room(R,p,haze)*mix(vec3(.68,.71,.75),vec3(.96),pow(sat(1.+dot(n,rd)),5.));
    c*=.91+.15*scuff+.11*grain;
    if(hit.y==2.)c*=vec3(.38,.31,.24)*(.40+.6*smoothstep(.077,.084,seam))*(.57+.68*grain);
    if(hit.y==3.)c*=.68+.32*smoothstep(.0,.008,.077-seam);
    float salt=smoothstep(.51,.72,fbm2(uvp*95.)+.15*grain);
    if(hit.y==1.){
        c=mix(vec3(.043,.038,.036),vec3(.67,.64,.55),salt)*(.28+key)*(.23+1.23*grain);
        c*=.38+.62*smoothstep(.0,.15,-a.y);
    }else{
        c=mix(c,vec3(.38,.161,.06)*(.48+key),.73*(1.-smoothstep(.0,.037,a.y)));
        c=mix(c,vec3(.48,.46,.41)*(.4+key),salt*a.z*.23);
    }
    float grime=bell((seam-.092)*87.)*smoothstep(.21,.74,fbm2(polish*62.+p.z*27.));
    c=mix(c,vec3(.162,.078,.032)*(.4+grain)*(.32+key),grime);
    return c*ao;
}
void main(){
    float phase=6.2831853*fract(uTime/3.);
    sweep=1.24*sin(phase+.49);tilt=.155*cos(phase+.49);opening=sat(uOpen);
    vec3 col=.5*(render(gl_FragCoord.xy+vec2(-.24,.19))+render(gl_FragCoord.xy+vec2(.24,-.19)));
    col=pow(.002+.96*acesToneMap(col),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
