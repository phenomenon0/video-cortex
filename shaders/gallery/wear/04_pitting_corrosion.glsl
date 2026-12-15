#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-04-pitting-corrosion
// Macro section of pitted steel beside a chipped sea-green enamel coating.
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

// Filmic mapping after Krzysztof Narkowicz (THIRD_PARTY_NOTICES.md).
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
struct Plate {float z,coat,scale,lip,depth,stain,chip; vec2 offset; float radius;};
float edgeAt(vec2 p){
    vec2 q=rotate(.22)*p;
    return q.y-.46-.27*sin(2.5*q.x)-.68*(fbm(q*5.)-.5)-.19*(fbm(q*23.+9.)-.5)-.061*(fbm(p*95.)-.5);
}
Plate relief(vec2 p){
    vec2 q=rotate(.22)*p;
    float mott=fbm(q*4.);
    float grit=fbm(p*95.);
    float crust=fbm(q*23.+9.);
    float edge=edgeAt(p);
    float coat=smoothstep(-.003,.004,edge);
    float chip=bell(edge/.036);
    float depth=0.,lip=0.,stain=0.,radius=.1;
    vec2 delta=vec2(0.);
    float attack=smoothstep(.32,.69,mott+.12*bell(edge/.19));
    for(int k=0;k<4;k++){
        float f=float(k),span=.74*exp2(-1.46*f);
        mat2 rot=rotate(f*.83+.22);
        vec2 g=rot*p/span+vec2(3.2,9.1)*f;
        vec2 w=g+.13*(vec2(fbm(g*3.),fbm(g*3.+82.))-.5);
        float erosion=.37*(fbm(g*16.)-.5)+.2*(grit-.5);
        vec2 cell=floor(w);
        for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
            vec2 id=cell+vec2(i,j);
            vec2 d=w-id-.10-.80*vec2(hash(id+1.),hash(id+8.));
            float seed=hash(id+41.);
            float r=(.038+.31*sq(hash(id+4.)))*(k==0?1.:.06+.99*attack);
            float bowl=length(d*vec2(.82+seed*.47,1.))/r;
            float t=bowl+erosion;
            // Fine spalling is concentrated at the opening.
            float wall=bowl+erosion*(.017+.28*smoothstep(.58,1.,bowl));
            float h=span*r*(.49+.31*seed)*smoothstep(0.,.41,1.-wall)*(.83+.17*sat(1.-wall));
            if(h>depth){depth=h;delta=transpose(rot)*d*span;radius=r*span;}
            lip=max(lip,bell((t-.97)/.18)*(.48+.52*seed));
            stain=max(stain,(1.-smoothstep(.84,1.85,t))*(.52+.48*seed));
        }
    }
    float oxide=smoothstep(.24,.73,.61*stain+.57*chip+.86*(crust-.49)+.48*(grit-.5)+.23*attack);
    oxide=max(oxide,smoothstep(.02,.35,depth/radius)*.92);
    float brush=noise(q*vec2(9.,360.));
    float z=-depth+.0026*lip+.006*oxide*(grit+crust-.75)+.00044*(brush-.5)+.0007*(grit-.5);
    z=mix(z,.018+.004*chip+.003*mott+.0012*crust+.00032*grit,coat);
    return Plate(z,coat,oxide,lip,depth/radius,stain,chip,delta,radius);
}
vec3 study(vec2 p,float px){
    Plate s=relief(p);
    float e=max(.00062,px*.45);
    vec2 slope=vec2(relief(p+vec2(e,0)).z-relief(p-vec2(e,0)).z,
                    relief(p+vec2(0,e)).z-relief(p-vec2(0,e)).z)/(2.*e);
    vec3 n=normalize(vec3(-slope,1.));
    float a=6.2831853*fract(uTime/3.)-.18;
    vec2 dir=vec2(cos(a),sin(a));
    float altitude=.86+.28*sin(a);
    if(uLightMode==2)altitude=.2;
    if(uLightMode==3){dir=vec2(.07,-.998);altitude=.42;}
    vec3 l=normalize(vec3(dir,altitude));
    float reach=length(s.offset/s.radius+dir*s.depth/altitude);
    float shadow=1.-smoothstep(.69,1.18,reach)*smoothstep(.015,.22,s.depth);
    // Project the raised coating towards the lamp, with soft penumbra.
    vec2 ray=dir*.020/altitude;
    float cover=.48*smoothstep(-.012,.012,edgeAt(p+.3*ray))
               +.34*smoothstep(-.018,.018,edgeAt(p+.68*ray))
               +.18*smoothstep(-.024,.024,edgeAt(p+ray));
    shadow=mix(shadow*(1.-.87*cover),1.,s.coat);
    float ao=exp(-1.55*s.depth)*(1.-.38*s.chip*(1.-s.coat));
    float key=max(0.,dot(n,l))*shadow;
    vec2 q=rotate(.22)*p;
    float grain=noise(q*vec2(14.,398.));
    float salt=fbm(p*121.);
    float tone=fbm(p*6.);
    vec3 R=reflect(vec3(0,0,-1),n);
    vec2 axis=vec2(.93,.368);
    // Broad strip reflection sweeping across the sanding marks.
    float strip=dot(R.xy+.5*p,axis)-.69*cos(a);
    float shine=bell(strip/.31)+.34*bell((strip+.41)/.09);
    float spec=pow(max(dot(n,normalize(l+vec3(0,0,1))),0.),23.);
    vec3 light=vec3(.188,.208,.25)+vec3(1.12,1.,.85)*key;
    vec3 steel=(vec3(.09,.118,.15)+vec3(.39,.435,.47)*shine*shadow+.18*spec*shadow+.06*key)
        *(.4+.72*tone+.46*(grain-.5)+.26*(salt-.5))*(1.-.62*s.stain);
    vec3 rust=mix(vec3(.057,.023,.014),vec3(.435,.137,.038),smoothstep(.29,.83,salt+.48*(tone-.5)+.10*s.lip-.19*s.depth+.34*(fbm(p*17.)-.5)));
    float wash=smoothstep(.27,.86,s.stain*.51+s.chip*.32+fbm(p*vec2(20.,6.))-.21);
    steel*=mix(vec3(1.),vec3(.57,.28,.13),wash);
    vec3 bare=mix(steel,rust*light+.058*spec*shadow,s.scale);
    vec3 paint=mix(vec3(.012,.059,.062),vec3(.055,.271,.222),tone)*light
        +.021*shine+.06*spec;
    vec3 c=mix(bare*ao,paint,s.coat)+.002;
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.4545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return c;
}
void main(){
    float px=(uCamMode==1?.8:2.)/max(1.,min(uResolution.x,uResolution.y));
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(.42,.13);
    fragColor=vec4(.5*(study(p+px*vec2(.22,.21),px)+study(p-px*vec2(.22,.21),px)),1.);
}
