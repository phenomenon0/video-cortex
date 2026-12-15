#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-10-compressed-footprint-with-displaced-snow
// Boot track | imprinted lug cavities, a collapsed welt and displaced powder.
// uResolution: viewport in pixels. Optional uPressure: -1 untouched, 0 settled footprint, +1 deeper loading.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uPressure;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
out vec4 fragColor;

// A smooth shoulder preserves separation between the brightest ice facets.
vec4 resolveSnow(vec3 rgb) {
    vec3 high = max(rgb - .82, vec3(0));
    rgb = min(rgb, vec3(.82)) + .17 * (1.0 - exp(-high / .17));
    if (uLightMode == 1) rgb = vec3(dot(rgb, vec3(.2126,.7152,.0722)));
    return vec4(rgb, 1);
}

const float PI=3.14159265;
const float TAU=6.28318531;
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float gauss(float x){return exp(-x*x);}
uniform float uTime;
// Physical coordinates in centimetres, x across the boot, y towards toe.
float load;
float joinSoft(float a,float b,float r){
    float k=max(0.,r-abs(a-b));return min(a,b)-.25*k*k/r;
}
float rounded(vec2 p,vec2 b,float r){
    vec2 d=abs(p)-b+r;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-r;
}
float last(vec2 p){

    float fore=rounded(p-vec2(-.42,6.4),vec2(5.56,8.6),4.96);
    float heel=rounded(p-vec2(.63,-9.2),vec2(4.38,5.8),3.45);
    float instep=rounded(p-vec2(.79,-3.),vec2(3.72,6.9),2.8);
    return joinSoft(joinSoft(fore,instep,2.6),heel,1.65);
}
float tread(vec2 p,float d){
    bool front=p.y>-4.3;
    vec2 q=p;
    q.x-=front?-.42:.63;
    q.x=abs(q.x);
    q.y=front?p.y-5.8:-p.y-10.;
    float y=mod(q.y-.22*(q.x-4.)+1.52,3.04)-1.52;
    float wing=rounded(vec2(q.x-4.28,y),vec2(1.66,.91),.24);
    float notch=rounded(vec2(q.x-2.72,y+.15),vec2(.65,.32),.12);
    wing=max(wing,-notch);
    // Fold after shearing, so no bevel is sliced at a period boundary.
    float row=mod(q.y+.48*q.x+1.04,3.04)-1.52;
    float bar=rounded(vec2(q.x-.78,row),vec2(1.32,.83),.21);
    bar=max(bar,.12-abs(row+.065));
    float arch=front?-1.85-p.y:p.y+6.3;
    float tip=abs(p.y);
    float end=13.07+.31*q.x-tip;
    float blocks=max(min(wing,bar),.43-end);
    return max(max(min(blocks,end),arch),d+.63);
}
const mat2 spin=mat2(.8,.6,-.6,.8);
float surface(vec2 p){
    vec2 wind=spin*p;
    float drift=1.94*(fbm(wind*vec2(.072,.145))-.48);
    float grain=noise2(spin*p*3.24)-.5;
    float grit=noise2(p*7.2)-.5;
    float ground=drift+.16*(noise2(wind*vec2(.36,.84))-.5)+.069*grain+.032*grit;
    if(load<=0.)return ground;
    float d=last(p);
    if(d>8.)return ground;
    float crust=noise2(p*1.13)-.5;
    float pressure=2.48+1.06*gauss((p.y+10.6)/4.9)+.63*gauss((p.y-6.)/5.1)-.85*gauss((p.y+3.4)/2.5);
    float broken=d+.47*crust+.255*grain+.084*grit+.68*(noise2(p*.48)-.5);
    float edge=smoothstep(-.78,.89,broken);
    float bed=-pressure*.88+.073*grain+.084*crust+.041*grit;
    if(edge<1.)bed-=.63*(1.-smoothstep(-.18,.14,tread(p,d)+.153*grain+.11*crust+.084*grit));
    float thrust=.19+.79*smoothstep(.26,.77,noise2(p*.32))+.54*gauss((p.y-14.)/3.)+.33*gauss((p.y+14.)/2.8);
    float bank=0.;
    if(d>-5.4){
        float scatter=noise2(p*.73+grain*.19);
        float fracture=noise2(spin*p*1.75+crust*.33);
        float piles=smoothstep(.39,.9,scatter+.15*grain+.24*crust+.08*grit);
        float chips=smoothstep(.54,.91,fracture+.18*grit+.21*grain);
        float crumbs=smoothstep(.20,.54,grain+.38*grit);
        bank=thrust*(gauss((broken-1.08)/1.23)*(.67+.8*crust)+(1.04*piles+(.18+.24*piles)*chips+.117*crumbs)*gauss((d-1.74)/2.6));
        bed+=(.39*chips+.45*piles+.14*crumbs)*gauss((d+.81)/1.67);
        bed+=smoothstep(-5.4,-3.,d)*.102*crumbs*smoothstep(.44,.67,scatter);
    }
    return mix(ground,mix(bed,ground+bank,edge),load);
}
vec3 render(vec2 uv){
    vec2 slope=vec2(.16,.195);
    float hi=6.,lo=hi;
    for(int i=0;i<122;i++){
        lo=hi-.105;
        if(lo<=surface(uv+lo*slope))break;
        hi=lo;
    }
    for(int i=0;i<8;i++){
        float m=(hi+lo)*.5;
        if(m>surface(uv+m*slope))hi=m;else lo=m;
    }
    float h=(lo+hi)*.5;
    vec2 p=uv+h*slope;
    float pack=smoothstep(.35,2.65,-h);
    vec2 e=vec2(uCamMode==1?.032:.057,0);
    vec2 grad=vec2(surface(p+e)-surface(p-e),surface(p+e.yx)-surface(p-e.yx))/(2.*e.x);
    vec3 n=normalize(vec3(-grad,1));
    float phase=TAU*fract(uTime/3.);
    float az=1.92+1.29*sin(phase+.77);
    float altitude=1.12+.38*cos(phase+.77);
    if(uLightMode==2)altitude=.24;
    if(uLightMode==3){az=1.05+.7*sin(phase);altitude=.46;}
    vec2 dir=vec2(cos(az),sin(az));
    vec3 sun=normalize(vec3(dir,altitude));
    float horizon=-1.;
    float r=.085;
    for(int i=0;i<39;i++){
        horizon=max(horizon,(surface(p+r*dir)-h-.052)/r);
        r=r*1.086+.047;
    }
    float lit=smoothstep(-.38,.39,altitude-horizon);
    float oc=0.;
    for(int i=0;i<6;i++){
        vec2 v=vec2(cos(float(i)*1.0472),sin(float(i)*1.0472));
        oc+=sat(max((surface(p+.44*v)-h)/.86,(surface(p+2.1*v)-h)/3.5));
    }
    // Independent oblique projections keep crystals short on steep cut faces.
    float grain=noise2((p+vec2(.52,-.71)*h)*12.)-.5;
    float frost=noise2((spin*p+vec2(-.75,.12)*h)*25.)-.5;
    vec3 crystal=normalize(n+.29*vec3(grain,frost,-grain*frost));
    float ndl=max(0.,dot(crystal,sun)+.09);
    vec3 sky=vec3(.536,.668,.814)*(.82+.18*n.z)*(1.-.094*oc)*(1.-.23*pack);
    vec3 c=sky+vec3(.57,.43,.298)*lit*ndl;
    c*=1.+(.19*grain+.15*frost)*(1.-.39*pack);
    c+=.48*lit*smoothstep(.34,.51,frost)*ndl*smoothstep(-.2,.32,grain+.16*sun.x);
    return c;
}
void main(){
    load=1.+clamp(uPressure,-1.,0.)+.30*clamp(uPressure,0.,1.);
    float px=max(48./uResolution.x,36./uResolution.y);
    mat2 rot=mat2(.758,-.652,.652,.758);
    vec2 uv=rot*((gl_FragCoord.xy-.5*uResolution)*px)+vec2(.12,.34);
    if(uCamMode==1)uv=uv*.4+vec2(2.05,6.7);
    vec2 delta=px*vec2(.278,.092)*(uCamMode==1?.4:1.);
    fragColor=resolveSnow(.5*(render(uv+delta)+render(uv-delta)));
}
