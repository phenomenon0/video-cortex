#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-03-fretting-marks-around-a-joint
// Displaced washer exposes oxidized fretting crescents on a machined joint face.
// WebGL2 fullscreen pass. Set uResolution to drawing-buffer pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    uvec2 cell=uvec2(ivec2(floor(p)));
    uint h=(cell.x+731u)*15485863u ^ (cell.y+1871u)*32452843u;
    h=(h^(h>>13u))*49979687u;
    h=(h^(h>>16u))*67867967u;
    return float((h^(h>>11u))>>8u)/16777216.;
}

float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}

mat2 rotate(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float fbm(vec2 p) {
    mat2 m=mat2(1.73,1.12,-1.12,1.73);
    vec2 a=m*p+11., b=m*a+7.;
    return .53*noise(p)+.265*noise(a)+.135*noise(b)+.07*noise(m*b);
}

uniform float uTime;
uniform int uLightMode,uCamMode;
uniform float uOpen;
const float TAU=6.283185307;
const vec2 bore=vec2(-.635,-.28), seat=-bore;
const vec3 V=vec3(0,-.65,.7599342);
vec3 lamp;
float px;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float washer(vec3 p){
    vec2 d=abs(vec2(length(p.xy-seat)-.426,p.z-.059))-vec2(.142,.049);
    return min(max(d.x,d.y),0.)+length(max(d,0.))-.01;
}
// One continuous helical groove, with flattened crests and roots.
float tap(vec3 p){
    vec2 q=p.xy-bore;
    float flank=abs(fract(p.z/.061-atan(q.y,q.x+1.e-8)/TAU)-.5);
    return max(.257+p.z,.209+.031*smoothstep(.065,.45,flank))-length(q);
}
float shape(vec3 p,bool ring){return ring?washer(p):tap(p);}
vec3 normalAt(vec3 p,bool ring){
    vec2 e=vec2(1,-1);
    return normalize(e.xyy*shape(p+.00038*e.xyy,ring)+e.yyx*shape(p+.00038*e.yyx,ring)
                    +e.yxy*shape(p+.00038*e.yxy,ring)+e.xxx*shape(p+.00038*e.xxx,ring));
}
vec3 room(vec3 p,vec3 n,float blur){
    vec3 r=reflect(-V,n);
    vec3 h=normalize(lamp-p);
    float key=bell((r.x-h.x+.24*(r.y-h.y))/(.09+blur))*bell((r.y-h.y)/.53);
    float rim=bell((r.y+.39*r.x+.46)/(.06+blur));
    float white=smoothstep(.31-blur,.31+blur,r.x-.35*r.z);
    return vec3(.038,.047,.058)+vec3(2.7,2.34,1.94)*key+vec3(.84,.94,1.14)*rim
            +vec3(.45,.52,.63)*white+.27*bell((r.x+.72)/(.047+blur));
}
float scratch(vec2 p){
    float k=noise(p*vec2(4.,325.));
    return smoothstep(.875,.99,k)*smoothstep(.49,.81,noise(p*17.));
}
vec3 steel(vec3 p,bool ring){
    vec3 n=normalAt(p,ring);
    vec2 q=p.xy-(ring?seat:bore);
    vec3 rad=vec3(normalize(q),0);
    vec3 tanDir=vec3(-rad.y,rad.x,0);
    float grain=noise((p.xy+p.z*.71)*340.)-.5;
    float cut=noise(vec2(length(q)*268.,p.z*32.))-.5;
    float scuff=ring?scratch(rotate(.68)*q)+scratch(rotate(-.19)*q):0.;
    float stain=fbm(p.xy*15.)-.5;
    vec3 bump=rad*(.09*cut+.05*grain+.11*scuff)+tanDir*(.041*grain+.036*stain);
    n=normalize(n+bump);
    vec3 L=normalize(lamp-p);
    vec3 h=normalize(V+L);
    float fan=(.47+.53*smoothstep(.01,.23,length(h.xy)))*bell(dot(h,tanDir)/.084)*bell(dot(h,rad)/.62);
    float side=1.-smoothstep(.1,.95,n.z);
    vec3 c=room(p,n,.097+.09*stain);
    if(ring){
        c=mix(c,.19*c+vec3(.095,.12,.15)+vec3(.98,.89,.78)*fan+
          vec3(.48,.58,.72)*bell(dot(tanDir,normalize(vec3(.71,-.33,.5)))/.19),1.-side);
        c*=.14+.86*smoothstep(.0,.098,p.z);
        c*=1.-.47*side*max(0.,-rad.y);
        c*=mix(.55,1.,smoothstep(.272,.31,length(q)));
    }else{
        float depth=max(0.,-p.z);
        c=min(c,vec3(.87))*mix(.35,1.,smoothstep(.0,.35,dot(n,V)));
        c=(c+.18*max(dot(L,n),0.))*(.025+.975*exp(-depth*15.));
        c*=.21+.79*smoothstep(-.49,-.05,p.z);
    }
    return c*vec3(.65,.7,.74)*(.9+.38*cut+.21*grain-.44*stain-.42*scuff)+.003;
}
vec3 plate(vec2 p){
    vec2 q=p-bore;
    float r=length(q);
    vec2 axis=q/max(.0001,r);
    vec2 uv=rotate(-.18)*q;
    float seam=abs(uv.y+.844);
    float grind=noise(uv*vec2(6.,336.))-.5;
    float nick=scratch(rotate(.64)*uv)+scratch(rotate(-.45)*uv)+scratch(rotate(-1.2)*uv);
    float stain=fbm(uv*5.);
    float grain=noise(uv*353.);
    float flake=fbm(uv*55.);
    float mottled=fbm(uv*16.);
    // Opposed slip lobes. Burnishing and expelled debris share the load field.
    float load=sq(dot(axis,vec2(.941,.338)))+.13*axis.x+.82*(mottled-.5)+.45*(flake-.5);
    float boundary=max(.284-r,r-.568);
    float bed=1.-smoothstep(-.004,.003,boundary);
    float rubbed=bed*smoothstep(.03,.68,load+.19);
    float arc=noise(vec2(r*198.,dot(axis,vec2(-3.,7.))))*.64+.36*noise(vec2(405.*r,axis.y*13.));
    float grit=.44*flake+.125*grain+.435*mottled;
    float debris=bell(max(boundary,0.)/.054)*smoothstep(.28,.9,load)*smoothstep(.475,.65,grit);
    float scale=smoothstep(.17,.65,load)*bed*smoothstep(.29,.54,grit+.36*(arc-.5));
    float oxide=max(debris,scale);
    float polish=rubbed*smoothstep(.56,.83,arc)*(1.-debris);
    oxide*=1.-.88*polish;
    float height=.00045*grind+.00025*nick+.00104*oxide*(grit+.31*grain)
                 -.0014*rubbed*(.55+arc)+.00017*grain;
    vec3 n=normalize(vec3(-dFdx(height),-V.z*dFdy(height),px));
    vec3 L=normalize(lamp-vec3(p,0));
    vec3 refl=reflect(-V,n);
    float light=bell((refl.x-L.x+.24*(refl.y-L.y))/.28)*bell((refl.y-L.y)/.52);
    vec3 c=vec3(.083,.102,.124)+vec3(.305,.31,.32)*light+.035*bell((uv.x-.29*uv.y)/.82);
    c*=.6+.64*stain+.36*grind+.23*(grain-.5)-.27*nick;
    c*=1.-.72*rubbed;
    c*=.84+.16*smoothstep(.259,.289,r);
    c*=1.-.24*bed*smoothstep(.18,.69,load)*bell((r-.553)/.022);
    c+=vec3(.42,.385,.32)*polish*(.38+light);
    vec3 rust=mix(vec3(.032,.010,.006),vec3(.31,.078,.026),smoothstep(.41,.67,grit+.08*debris-.038*scale));
    c=mix(c,rust*(.24+1.07*max(0.,dot(L,n)))*(.64+.62*grain),oxide);
    c*=.065+.935*smoothstep(.004,.011,seam);
    c+=.27*bell((uv.y+.832)/.0028);
    // Project the washer volume onto the face along the inspection light.
    vec2 w=p-seat;
    vec2 shift=L.xy*.112/L.z;
    float t=clamp(-dot(w,shift)/max(.00001,dot(shift,shift)),0.,1.);
    float d=max(length(w+t*shift)-.574,.277-max(length(w),length(w+shift)));
    float ao=abs(length(w)-.426)-.152;
    c*=.16+.84*smoothstep(-.032,.046,d);
    c*=.28+.72*smoothstep(.0,.105,ao);
    return c;
}
vec3 sampleJoint(vec2 pos){
    vec2 p=(pos-.5*uResolution)*px/vec2(1.,V.z)+(uCamMode==1?bore+vec2(.276,.045):vec2(0,.04));
    vec3 color=plate(p);
    bool ring=length(p-seat)<.72;
    if(ring||length(p-bore)<.257){
        vec3 point=vec3(p,0)+V*(ring?.156:0.);
        if(!ring)color=vec3(.003);
        for(int j=0;j<95;j++){
            float d=shape(point,ring);
            if(d<.00018){color=steel(point,ring);break;}
            point-=V*d*(ring?.96:.43);
            if(point.z<(ring?0.:-.58))break;
        }
    }
    return color;
}
void main(){
    float phase=TAU*fract(uTime/3.);
    lamp=vec3(1.38*cos(phase),1.62+.48*sin(phase),1.65+.28*sin(phase));
    if(uLightMode==2)lamp.z=.54;
    if(uLightMode==3)lamp.y=3.6;
    px=max(2.78/uResolution.x,2.04/uResolution.y)*(uCamMode==1?.41:1.);
    vec3 c=.5*(sampleJoint(gl_FragCoord.xy+vec2(.23,-.21))+sampleJoint(gl_FragCoord.xy-vec2(.23,-.21)));
    c*=1.-.34*dot((gl_FragCoord.xy/uResolution-.5),(gl_FragCoord.xy/uResolution-.5));
    // Narkowicz ACES filmic fit
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
