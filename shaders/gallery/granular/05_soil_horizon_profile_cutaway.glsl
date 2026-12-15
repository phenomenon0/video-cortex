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
// Hash & Procedural Noise Utilities
// -----------------------------------------------------------------------------

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise3D(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}

// Soil horizon profile cutaway | granular/lib/05_soil_horizon_profile_cutaway.glsl
// Original study 1c02d7a. Hoskins hashes, Quilez SDF and tetrahedral normal,
// Narkowicz filmic curve. See credit.md and THIRD_PARTY_NOTICES.md.
#define N noise3D
#define S smoothstep
float sat(float x){return clamp(x,0.,1.);}
float f(vec3 p){return N(p)*.54+N(p*2.13+34.)*.28+N(p*4.41-11.)*.18;}
float turf(vec2 q){return 1.46+.17*(f(vec3(q*3.,4.))-.5)-.046*q.x+.036*(N(vec3(q*24.,3.))-.5)+.016*(N(vec3(q*69.,7.))-.5);}
vec2 cut;
float scene(vec3 p){
    float side=max(abs(p.x)-.79,abs(p.z)-.54);
    if(max(side,p.y-1.58)>.09)return max(side,p.y-1.58)-.06;
    float crest=turf(p.xz);
    float shelf=.10*S(.31,.38,p.y)+.095*S(.85,.92,p.y)+.065*S(1.08,1.13,p.y);
    float wall=max(side,min(p.x-cut.x+shelf,p.z-cut.y+shelf));
    float soil;
    float a=S(1.08,1.33,p.y);
    vec3 q=p; q.y+=1.65*(min(p.y,.4)-.4);
    float relief=(N(q*8.)-.5)*.034+(N(q*23.)-.5)*.021+(N(q*61.)-.5)*.010;
    soil=max(wall-relief*(1.+.55*a),p.y-crest);
    return max(soil,-p.y);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.0016;
    return normalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)+k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
}
float shade(vec3 p,vec3 l){
    float t=.012,r=1.;
    for(int i=0;i<42;i++){
        vec3 q=p+t*l;
        float coarse=max(max(abs(q.x)-.79,abs(q.z)-.54),q.y-1.46);
        float d=mix(scene(q),coarse,S(.035,.088,coarse));
        r=min(r,3.1*d/t);t+=max(.009,d*.74);
        if(r<.001||t>3.3)break;
    }
    return sat(r);
}
// Warped joints and angular fragments in a cut plane.
vec3 cells(vec2 p){
    vec2 b=floor(p);vec3 v=vec3(8.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 z=b+vec2(i,j);
        vec3 h=hash33(vec3(z,12.3));
        vec2 a=z+.09+.82*h.xy-p;
        float d=dot(a,a);
        if(d<v.x)v=vec3(d,v.x,h.z);
        else v.y=min(v.y,d);
    }
    v.xy=sqrt(v.xy);v.y-=v.x;return v;
}
float root(vec2 p){
    float r=1.;
    p.x+=.065*(f(vec3(p*6.,8.))-.5)+.013*(f(vec3(p*38.,2.))-.5);
    for(int i=0;i<13;i++){
        vec3 h=hash33(vec3(float(i),3,6));
        float t=(1.48-p.y)/(.21+.48*h.z);
        float x=p.x-(h.x*1.44-.75)-.24*(h.y-.5)*t-.017*sin(t*7.+h.x*33.);
        float w=(.002+.004*h.y)*(1.-sat(t));
        r=min(r,max(abs(x)-w,max(-t,t-1.)*.1));
        for(int j=0;j<4;j++){
            float u=t-.15*float(j+1);
            float a=(j%2==0?1.:-1.)*(.13+.17*h.x);
            r=min(r,max(abs(x-u*a)-w*.68*(1.-sat(u/.31)),max(-u,u-.29)*.14));
        }
    }
    return r;
}
vec3 soilColor(vec3 p,inout vec3 n,float px){
    vec2 uv=vec2(p.x-p.z,p.y);
    vec3 w=vec3(f(p*11.),f(p*16.+54.),f(p*31.-17.))-.5;
    float fines=f(p*117.)-.5,grit=N(p*335.)-.5;
    float y=p.y+.095*w.x+.052*w.z+.018*fines;
    float c=1.-S(.29,.51,y+.18*p.x+.24*(f(p*4.)-.5));
    float a=S(1.09,1.21,y+.16*(f(p*4.+61.)-.5));
    float e=S(.88,1.01,y+.10*p.x+.32*(f(p*vec3(6,2,6))-.5));
    float b=(1.-e)*(1.-c);
    vec3 block=cells((uv+w.xy*.105)*vec2(4.,13.)+vec2(0,p.x*2.));
    vec3 ped=cells((uv+w.yz*.093)*vec2(9.,4.));
    float fissure=(1.-S(.005,.088,ped.y))*b*S(.21,.6,N(p*6.));
    float joint=(1.-S(.01,.13,block.y))*c;
    vec3 col=mix(vec3(.17,.052,.021),vec3(.396,.174,.063),S(-.22,.22,w.x+.6*w.y));
    col=mix(col,mix(vec3(.074,.057,.047),vec3(.32,.277,.209),block.z),c);
    col=mix(col,vec3(.44,.348,.239)*(.96+1.4*w.z),e);
    col=mix(col,vec3(.065,.029,.013)*(1.+1.5*w.y),a);
    vec3 grain=cells((uv+.017*w.xy+fines*.006)*74.);
    float sand=N(p*369.+5.);
    float pore=S(.57,.91,N(p*138.)+.3*w.x);
    vec3 peb=cells((uv+w.xy*.028)*vec2(17.,23.));
    float stone=(1.-S(.21,.295,peb.x))*S(.71,.77,peb.z)*(1.-a);
    col*=1.-.79*max(joint,fissure);
    col=mix(col,vec3(.225,.18,.136)*(1.+1.9*w.y),stone);
    col*=.97+.97*fines+.58*grit+.55*w.y+.16*(grain.z-.5);
    col*=1.-.67*pore;
    col*=1.-.58*(1.-S(.02,.21,grain.y))*S(.3,.75,N(p*47.));
    col+=vec3(.114,.086,.054)*S(.73,.94,sand)*(.2+.8*grain.z);
    float moss=S(1.392,1.47,y)*S(-.18,.09,w.y+.4*w.x);
    col=mix(col,mix(vec3(.039,.056,.008),vec3(.235,.285,.038),sat(.47+fines+w.x)),moss);
    if(p.y>.72){
        vec2 rp=vec2(p.x+.15*(.54-p.z),p.y);
        float d=root(rp);
        float grad=(root(rp+vec2(.001,0))-d)*1000.;
        float fiber=(1.-S(-px*.56,px*.56,d))*S(-.19,.0,w.x+.08)*(1.-moss)*(1.-S(1.385,1.45,p.y));
        n=normalize(mix(n,normalize(vec3(grad*.77,.18,1)),fiber));
        col*=.45+.55*S(.0,.006,d);
        col=mix(col,vec3(.52,.31,.136)*(.72+.42*fines),fiber);
    }
    vec3 bump=vec3(N(p*168.),N(p*168.+71.),N(p*168.-42.))-.5;
    n=normalize(n+bump*1.02+w*.53);
    return max(col,.002);
}

// Intersect successive upright sections of the sward from back to front.
// Blades fan from individual crowns, with bending concentrated near the tips.
vec3 meadow(vec3 ro,vec3 rd,float hit,vec3 sun,float px,vec3 rgb){
    for(int i=0;i<24;i++){
        float row=float(i);
        float z=-.482+.042*row;
        float t=(z-ro.z)/rd.z;
        vec3 p=ro+t*rd;
        if(t>hit||p.y<1.30||p.y>1.82||abs(p.x)>.9)continue;
        float cell=floor(p.x*14.);
        for(int j=-2;j<=2;j++){
            vec3 seed=vec3(cell+float(j),row,17.);
            vec3 h=hash33(seed);
            float x=(seed.x+.1+.8*h.x)/14.;
            if(abs(x)>.745||min(x-cut.x+.26,z-cut.y+.26)>-.044)continue;
            float base=turf(vec2(x,z))-.017;
            float y=p.y-base;
            float vigor=S(.19,.78,N(vec3(x*4.,z*4.,9.)));
            float height=.065+(.041+.095*vigor)*h.z;
            if(y<0.||y>height)continue;
            for(int k=0;k<8;k++){
                vec3 g=hash33(seed+vec3(1.1,2.7,float(k)*3.7));
                float u=y/(height*(.47+.53*g.y));
                if(u>1.)continue;
                float bend=(g.x-.5)*.125;
                float dx=p.x-x-.019*(g.x-.5)-u*(.023*(h.y-.28)+bend*(.32+.68*u));
                float w=(.0014+.0025*g.z)*(1.-u*u);
                float cover=(1.-S(-px*.5,px*.5,abs(dx)-w))*S(.1,.41,u);
                vec3 color=mix(vec3(.034,.061,.007),vec3(.28,.357,.055),.5*g.z+.5*u);
                color=mix(color,vec3(.48,.29,.085),S(.77,.99,g.y)*(1.-vigor));
                float l=.42+.55*sun.y+.34*sun.x*(2.*g.y-1.);
                color*=l*(.14+.89*u*u)*(.78+.34*S(-.001,.001,dx));
                rgb=mix(rgb,color,cover);
            }
        }
    }
    return rgb;
}
vec3 render(vec2 pixel){
    bool macro=uCamMode==1;
    float size=macro?.77:2.30;
    float px=size/uResolution.y;
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    float phase=6.2831853*fract(uTime/3.);
    float yaw=macro?.32:.54, pitch=macro?.17:.283;
    vec3 right=vec3(cos(yaw),0,-sin(yaw));
    vec3 eye=vec3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
    vec3 up=cross(eye,right);
    vec3 ro=(macro?vec3(.105,1.055,.41):vec3(0,.84,0))+eye*4.+size*(right*uv.x+up*uv.y);
    vec3 rd=-eye;
    vec3 light=normalize(vec3(.93*cos(phase),.82+.34*sin(phase),.71));
    if(uLightMode==2)light=normalize(vec3(-1,.29+.17*sin(phase),.21+.18*cos(phase)));
    if(uLightMode==3)light=normalize(vec3(.36+.57*cos(phase),.62+.23*sin(phase),-1));
    float floorT=-ro.y/rd.y,t=2.63;
    for(int i=0;i<152;i++){
        vec3 sampleP=ro+rd*t;
        if(sampleP.x<-.85||sampleP.z<-.61){t=floorT;break;}
        float d=scene(sampleP);
        if(d<.00032||t>5.45||t>=floorT)break;
        t+=.45*d;
    }
    bool bench=t>=floorT||t>5.45||scene(ro+rd*t)>.0005;
    vec3 p=ro+rd*(bench?floorT:t);
    vec3 n=bench?vec3(0,1,0):normalAt(p);
    float sh=bench?1.:shade(p+n*.008,light);
    if(bench){
        // Integrate a broad light cone against the cut profile, including the recess.
        sh=1.;
        for(int i=0;i<104;i++){
            float h=(float(i)+.45)/104.;
            float r=1.48*h*h;
            vec2 q=p.xz+r*light.xz/light.y;
            float stepBack=.10*S(.31,.38,r)+.095*S(.85,.92,r)+.065*S(1.08,1.13,r);
            float edge=max(max(abs(q.x)-.79,abs(q.y)-.54),min(q.x-cut.x,q.y-cut.y)+stepBack);
            float pen=.017+.44*r/light.y;
            sh=min(sh,S(-pen,pen,edge));
        }
    }
    float ao=.22+.78*sat(.52*scene(p+n*.034)/.034+.48*scene(p+n*.125)/.125);
    vec3 col;
    if(bench){
        col=vec3(.079,.098,.099)*(.94+.08*N(p*230.));
        float dist=max(max(abs(p.x)-.79,abs(p.z)-.54),min(p.x-cut.x,p.z-cut.y));
        ao=.10+.90*S(-.026,.165,dist);
        col*=1.-.8*S(.55,.82,f(p*74.))*(1.-S(0.,.27,dist));
    }else col=soilColor(p,n,px);
    vec3 illum=vec3(.19,.218,.252)*(.93+.45*n.y)+vec3(1.42,1.25,1.06)*max(dot(n,light),0.)*sh;
    illum+=vec3(.43,.48,.56)*max(0.,dot(n,normalize(vec3(.56,.42,-1.))));
    vec3 rgb=col*illum*ao;
    if(!bench)rgb*=1.-.54*S(1.38,1.475,p.y);
    if(bench)rgb=mix(rgb,vec3(.025,.036,.04),S(1.25,4.,length(p.xz)));
    if((ro+rd*((.55-ro.z)/rd.z)).y>1.30)rgb=meadow(ro,rd,bench?floorT:t,light,px,rgb);

    rgb*=1.-.49*dot(uv,uv);
    rgb=max(rgb,vec3(.0016));
    return pow(clamp((rgb*(2.51*rgb+.03))/(rgb*(2.43*rgb+.59)+.14),0.,1.),vec3(.4545));
}
void main(){
    cut=mix(vec2(.48,.39),vec2(.09,.02),sat(uOpen));
    vec3 color=.5*(render(gl_FragCoord.xy+vec2(.22,-.27))+render(gl_FragCoord.xy-vec2(.22,-.27)));
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    fragColor=vec4(color,1);
}
