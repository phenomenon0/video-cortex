#version 300 es
// Hinged bivalve shell with growth lines
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-07-hinged-bivalve-shell-with-growth-lines
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen;
uniform float uTime;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
out vec4 fragColor;
const float PI=3.14159265359, TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
mat2 spin(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float rand(vec2 cell){
    uvec2 k=uvec2(ivec2(cell)); uint h=k.x*1597334677u+k.y*3812015801u+1136930381u;
    h=(h^(h>>16u))*2246822519u;return float(h^(h>>13u))/4294967295.;
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(rand(i),rand(i+vec2(1,0)),f.x),mix(rand(i+vec2(0,1)),rand(i+1.),f.x),f.y);
}
float grain(vec2 p){return .52*noise2(p)+.30*noise2(3.7*p)+.18*noise2(12.6*p);}
vec2 screen(){return (2.*gl_FragCoord.xy-uResolution)/min(uResolution.y,.95*uResolution.x);}
float pixel(){return 2./min(uResolution.y,.95*uResolution.x);}
// The hinge lies along X. Both shells grow towards +Y.
mat2 hinge;
float width;
float fan(float a){
    return .62*cos(a)+sqrt(.41-.36*sq(sin(a)));
}
float flutes(float a,float r){
    return 45.*a+.39*sin(7.*a+1.)+.21*sin(13.*a)+.27*sin(5.*r+3.*a);
}
// distance, fraction of adult growth, azimuth, signed depth
vec4 valve(vec3 q,float side){
    float a=atan(q.x,q.y+.055),r=length(q.xy+vec2(0,.055));
    float ph=flutes(a,r);
    float rib=cos(ph);
    float edge=fan(a)+.017*rib+.009*sin(9.*a+2.)+.004*sin(87.*a);
    float t=r/max(edge,.12);
    float d=r-edge;
    float ear=max(abs(q.x-.018)-.34+.64*q.y,q.y-.20);
    float k=max(.065-abs(d-ear),0.);
    d=max(.004-q.y,min(d,ear)-k*k/.26);
    float mask=smoothstep(0.,.23,q.y);
    float belly=max(0.,1.-sq((q.y-.56)/.625)-sq(q.x/.644));
    // Taper the shared corrugation near the umbo. Fill furrows
    // from within so that both inner faces reach the same lip.
    float dome=(side>0.?.19:.25)*belly*mask*smoothstep(0.,.14,-d);
    float ridge=(.019*rib+.002*cos(2.*ph))*mask*(.24+.76*min(r,1.));
    float wall=.007+.018*(1.-sat(t));
    float fill=.37*(.022+side*ridge)*smoothstep(.02,.17,belly)*smoothstep(0.,.12,-d)*mask;
    fill=min(fill,.35*dome);
    wall+=fill;
    float h=q.z-ridge-side*(wall+.0015+dome-2.*fill);
    vec2 f=vec2(.54*d,.46*(abs(h)-wall))+.0019;
    return vec4(min(max(f.x,f.y),0.)+length(max(f,0.))-.0019,t,a,h);
}
vec2 shells(vec3 p){
    vec3 q=vec3(p.x,hinge*p.yz);
    vec2 m=vec2(valve(q,1.).x,1.);
    float b=valve(p,-1.).x;
    if(b<m.x)m=vec2(b,-1.);
    float joint=length(vec3(max(abs(p.x)-.292,0.),p.y,p.z))-.029;
    if(joint<m.x)m=vec2(joint,2.);
    return m;
}
const float bed=-.290;
float scene(vec3 p){return min(p.z-bed,shells(p).x);}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=.00065;
    return normalize(k.xyy*scene(p+e*k.xyy)+k.yyx*scene(p+e*k.yyx)
                    +k.yxy*scene(p+e*k.yxy)+k.xxx*scene(p+e*k.xxx));
}
// Clearance / travel penumbra after Inigo Quilez (softshadow).
float shade(vec3 p,vec3 l){
    float sh=1.,t=.014;
    for(int i=0;i<50;i++){
        float h=shells(p+l*t).x;
        sh=min(sh,10.*h/t);
        t+=max(h,.009);
        if(sh<.01||t>2.||p.z+t*l.z>1.25)break;
    }
    return sat(sh);
}
// Embedded grains with a range of mineral colors and broken highlights.
vec3 sand(vec2 p,vec3 l){
    vec2 g=p*148.+vec2(noise2(p*27.),noise2(p*25.+17.))*1.3;
    float nearD=4.,color=0.;
    vec2 xy=vec2(0);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=floor(g)+vec2(i,j);
        vec2 r=g-id-.09-.82*vec2(rand(id),rand(id+37.));
        float d=dot(r,r)*(.65+.72*rand(id+8.));
        if(d<nearD){nearD=d;xy=r;color=rand(id+71.);}
    }
    vec3 nn=normalize(vec3(xy,.34));
    float z=grain(p*4.);
    vec3 stone=mix(vec3(.021,.041,.053),vec3(.095,.108,.12),color*color);
    stone=mix(stone,vec3(.39,.32,.22),smoothstep(.98,1.,color));
    return stone*(.22+.95*sat(dot(nn,l)))*(.17+1.45*z*z)*(.52+.68*noise2(p*487.))*(1.-.64*smoothstep(.04,.55,nearD));
}
vec3 render(vec2 uv){
    vec3 v=normalize(vec3(1.62,.83,1.81));
    vec3 right=normalize(cross(vec3(0,0,1),v));
    vec3 o=vec3(0,.56,.10)+right*uv.x+cross(v,right)*uv.y;
    float t=-1.9,stop=(o.z-bed)/v.z;
    vec2 hit=vec2(0.);
    for(int i=0;i<230;i++){
        vec3 q=o-v*t;
        hit=shells(q);
        if(hit.x<.00023||t>=stop)break;
        t+=hit.x;
    }
    if(t>=stop||hit.x>.00024){t=stop;hit.y=0.;}
    vec3 p=o-v*t;
    vec3 n=hit.y==0.?vec3(0,0,1):normalAt(p);
    vec3 l=normalize(uLightMode==2?vec3(-.8,.9,.18):uLightMode==3?vec3(-1.,-.6,.47):vec3(-.84,.53,1.02));
    float sh=shade(p+n*.006,l);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float s=.018*float(i*i);
        ao*=.54+.46*sat(2.2*scene(p+n*s)/s);
    }
    vec3 c;
    float gloss=.18;
    if(hit.y==0.){

        c=sand(p.xy,l)*exp(-.44*dot(uv,uv));
        gloss=.025;
    }else if(hit.y==2.){
        c=vec3(.135,.062,.028)*(.4+noise2(vec2(p.x*240.,p.y*12.)));
    }else{
        vec3 q=p;
        if(hit.y>0.)q.yz=hinge*p.yz;
        vec4 data=valve(q,hit.y);
        float a=data.z,tg=data.y;
        float r=length(q.xy+vec2(0,.055));
        float age=r/fan(a)+.004*sin(11.*a+8.*tg)+.002*noise2(q.xy*23.)+.001*noise2(q.xy*74.);
        float pause=noise2(vec2(age*17.,.2));
        float bands=noise2(vec2(age*48.,.5));
        float ray=grain(vec2(7.*a,age*2.));
        float wear=grain(q.xy*30.);
        float line=age*132.+.41*bands+.25*noise2(vec2(age*63.,a*4.));
        float lamella=noise2(vec2(line,1.));
        float fine=noise2(vec2(age*344.,a*14.));
        float pore=noise2(q.xy*569.);
        float chalk=smoothstep(.52,.69,ray*.54+wear*.21+.25*pause+.1*bands);
        c=mix(vec3(.105,.012,.009),vec3(.76,.188,.065),sat(.55*ray+.74*pause-.15));
        c=mix(c,vec3(1.,.76,.49),chalk);
        c*=.36+.36*bands+.48*lamella+.19*fine+.19*pore;
        // Intermittent checks in the shell, with a pale leading step
        // and a narrow occluded groove behind each new terrace.
        float acc=age*39.+.55*noise2(vec2(age*21.,.5))+.8*pause;
        float strength=.13+.87*noise2(vec2(floor(acc),.83));
        float check=fract(acc)-.5;
        float narrow=exp(-sq(check/.105))*strength;
        float rise=exp(-sq((check+.145)/.12))*strength;
        c*=1.+.48*rise-.64*narrow;
        float lip=smoothstep(.94,1.01,tg+.024*wear);
        c=mix(c,vec3(.86,.61,.39)*(.67+.38*wear),lip);
        vec3 radial=vec3(sin(a),cos(a),0.);
        if(hit.y>0.)radial.yz=transpose(hinge)*radial.yz;
        float inner=smoothstep(-.006,.006,-data.w*hit.y);
        vec3 pearl=vec3(.75,.58,.45)+.046*cos(vec3(2,4,6)+dot(n,v)*6.+age*9.+wear);
        // The adductor attachment interrupts the polished interior.
        vec2 scar=(q.xy-vec2(.069,.586))/vec2(.155,.116);
        float border=length(scar)+.09*(wear-.5)+.06*scar.x*scar.y;
        pearl*=1.-.16*exp(-sq((border-1.)/.065))-.09*(1.-smoothstep(.82,1.,border));
        c=mix(c,pearl*(.8+.23*wear+.08*lamella),inner*(1.-smoothstep(.89,1.,tg)));
        gloss=mix(.095,.42,inner);
        float slope=noise2(vec2(line+.25,1.))-noise2(vec2(line-.25,1.));
        vec3 bump=radial*(.55*slope+.27*(fine-.5)+.51*(rise-narrow))+.13*(vec3(pore,wear,lamella)-.5);
        n=normalize(n+(bump-n*dot(bump,n))*(1.-.83*inner));
    }
    float spec=pow(sat(dot(n,normalize(l+v))),54.);
    float rim=pow(1.-sat(dot(n,v)),3.);
    vec3 bounce=vec3(.38,.25,.18)*sat(dot(n,normalize(vec3(.9,-.3,.56))))*ao;
    vec3 col=c*(bounce*.38+vec3(.12,.155,.21)*ao*(.7+.3*n.z)+vec3(1.15,.99,.85)*sh*sat(dot(n,l)))+sh*spec*gloss;
    col+=vec3(.16,.21,.27)*rim*ao*sat(n.z+.24);
    return col+vec3(.002,.003,.004);
}
// Filmic curve by Krzysztof Narkowicz
void main(){
    float phase=TAU*fract(uTime/3.);
    float gape=.5+.5*cos(phase-1.4);
    hinge=spin(-mix(.065+.55*gape,1.25,clamp(uOpen,0.,1.)));
    width=uCamMode==1?.345:.79+.19*sat(uOpen);
    vec2 uv=screen()*width+vec2(-.055,.19)*sat(uOpen);
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 off=spin(float(i)*PI*.5)*vec2(.34,.13);
        c+=.25*render(uv+off*width*pixel());
    }
    c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
    c=pow(c,vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
