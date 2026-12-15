#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-02-overlapping-bud-scales
// Horse-chestnut twig | imbricate resinous scales over a stout terminal bud.
precision highp float;
uniform vec2 uResolution;
out vec4 fragColor;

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
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp int;
uniform float uTime;
uniform int uLightMode,uCamMode;
float yaw;
vec3 L;
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 film(vec3 x){
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),.0,1.),vec3(.45455));
}
vec3 forest(vec2 p){
    vec2 q=p+vec2(.10*yaw,0.);
    float v=fbm(rot(.32)*q*vec2(1.6,.65)+4.);
    vec3 c=mix(vec3(.009,.023,.029),vec3(.28,.34,.26),smoothstep(.22,.85,v+.21*p.y-.12*p.x));
    for(int i=0;i<32;i++){
        float k=float(i),s=hash(vec2(k,62.));
        vec2 d=q-vec2(3.4*hash(vec2(k,4.))-1.7,2.1*s-1.03);
        float r=.045+.19*hash(vec2(k,14.));
        c+=vec3(.147,.141,.107)*(.24+.76*s)*hash(vec2(k,7.))*(1.-smoothstep(.64,1.24,length(d)/r));
    }
    return c*(max(.1,1.-.17*dot(p,p)));
}
vec3 light(vec3 c,vec3 n,float ao,float wet,float thin){
    vec3 r=reflect(vec3(0,0,-1),n);
    float sun=sat(dot(n,L));
    float fres=pow(1.-sat(n.z),4.);
    vec3 color=c*(vec3(.24,.27,.32)*(.76+.46*n.y)+vec3(1.4,1.13,.78)*sun);
    float spot=sat(dot(r,L));
    color+=vec3(1.,.87,.65)*(.024*pow(spot,9.)+wet*(.28*pow(spot,26.)+1.3*pow(spot,178.)));
    color+=vec3(.64,.82,1.)*(.02+.23*fres)*smoothstep(.08,.89,r.y)*(wet+.1);
    color+=vec3(.94,.205,.023)*thin*(.1+.65*max(-L.z,0.))*(.25+.75*sat(dot(n.xy,L.xy)));
    return color*ao;
}
// Axial profile of the folded shoot. All dimensions in terminal bud lengths.
float body(float y){
    float t=sat(y);
    return .282*pow(max(.000001,sin(PI*(.113+.887*t))),.68)*(1.13-.62*t);
}
float radius(float y,float k){
    return body(y)*(1.+.034*k*smoothstep(-.045,.13,y));
}
float axis(float y){return .052*y*y-.018*sin(5.*y);}
float margin(float y,float a,float k,out float u){
    float phi=a-(.28+1.596*k+.18*sin(k*4.7)+.34*y+.09*sin(8.*y+k));
    u=acos(clamp(abs(cos(phi)),0.,1.));
    float variation=.032*sin(2.*phi+3.*k)+.021*cos(phi)+.008*sin(phi*7.+k);
    variation+=.005*(noise2(vec2(17.*a,6.*k))-.5)+.006*sin(11.*a+k);
    return 1.015-.151*k+variation-y-(.12+.036*k)*pow(u,1.62);
}
vec3 bud(vec2 p,float turn,vec3 bg,float small){
    float y=p.y+.018*sin(p.x*12.+.7)+.013*cos(17.*p.x+turn),x=p.x-axis(y);
    if(y<0.||y>=1.||abs(x)>radius(y,6.))return bg;
    float wall=0.;
    float ao=1.,a=0.,u=0.,gap=0.,k=6.,r=0.,angle=0.;
    for(int j=6;j>=0;j--){
        k=float(j); r=radius(y,k);
        if(abs(x)>=r)return bg;
        angle=asin(x/r);
        a=angle+turn;
        gap=margin(y,a,k,u);
        if(gap>.024||j==0)break;
        // Close the exposed radial section where a lip curves behind the tangent.
        float inner=radius(y,k-1.);
        float lo=inner,hi=r;
        float tmp;
        float stop=asin(clamp(x/inner,-1.,1.))+turn;
        if(margin(y,stop,k,tmp)>.024*sat((abs(x)-inner)/max(.00001,r-inner))){
            lo=max(lo,abs(x));
            for(int b=0;b<8;b++){
                float mid=.5*(lo+hi);
                float phi=asin(clamp(x/mid,-1.,1.))+turn;
                if(margin(y,phi,k,tmp)>.024*(mid-inner)/max(.00001,r-inner))lo=mid;
                else hi=mid;
            }
            angle=asin(clamp(x/lo,-1.,1.));a=angle+turn;
            wall=1.-(lo-inner)/max(.00001,r-inner);
            gap=margin(y,a,k,tmp);
            break;
        }
        if(abs(x)>inner)return bg;
        gap=min(gap,0.);
        ao*=1.-.91*exp(gap*31.);
    }
    float slope=(radius(y+.001,k)-radius(y-.001,k))*500.;
    vec3 radial=vec3(sin(angle),0,cos(angle)),T=vec3(cos(angle),0,-sin(angle));
    vec2 q=vec2(a+k*5.-.28*y,y);
    float fold=fbm(q*vec2(6.,3.))-.5;
    q.x+=.078*fold;
    float threads=fbm(q*vec2(39.,9.))-.5;
    float grain=fbm(q*vec2(90.,210.))-.5;
    float pool=fbm(q*vec2(13.,19.)+14.);
    float rim=k==0.?0.:gauss((gap-.004)/(.004+.013*pool));
    float edge=k==0.?0.:gauss(gap/.004);
    float dummy;
    float side=(margin(y,a+.002,k,dummy)-margin(y,a-.002,k,dummy))*250.;
    vec3 n=normalize(radial+T*(fold*.72+threads*.47+grain*.21-edge*side*2.6)
              +vec3(0.,-slope+pool*.17-.085+grain*.24+edge*.54,0.));
    n=normalize(n+smoothstep(.0,.36,wall)*(vec3(0.,.36,0.)-T*side*1.6));
    float pigment=sat(.59+.77*fold+.37*threads+.29*grain+.19*sin(k*4.)-.45*k/6.+.24*exp(-abs(gap)*9.));
    vec3 c=mix(vec3(.065,.009,.005),vec3(.41,.082,.016),pigment*pigment);
    c=mix(c,vec3(.61,.265,.052),rim*(.15+.56*pool+grain));
    c*=1.-.53*gauss((gap-.015)/.007)*step(.5,k);
    float wet=smoothstep(.17,.75,pool+.46*threads)+rim*.36;
    float resin=smoothstep(.55,.78,pool+.21*threads+.23*rim);
    c*=.83+.4*resin+.21*threads;
    float shadow=1.-.5*smoothstep(.19,.85,y)*small;
    n.xy=rot(.34-.84*sin(-.52-yaw)*small)*n.xy;
    c*=1.-.62*wall;
    wet*=1.-wall;
    resin*=1.-wall;
    return light(c,n,ao*shadow,wet*.7+.68*resin,(rim*.46+edge*.38)*(1.-.84*wall));
}
vec3 twig(vec2 p,vec3 bg){
    float y=p.y;
    if(y>.06)return bg;
    float x=p.x+.045*y+.013*sin(11.*y);
    float r=.111+.044*gauss((y+.225)/.144)+.038*gauss(y/.09)+.003*sin(y*18.)+.006*(fbm(vec2(y*53.,4.))-.5);
    if(abs(x)>=r)return bg;
    float b=asin(x/r),a=b+yaw;
    vec2 q=vec2(a*.15,y);
    float bark=fbm(q*vec2(93.,19.));
    float grain=fbm(q*240.);
    vec2 s=(q-vec2(-.078,-.331))/vec2(.108,.084);
    s.y+=.38*s.x*s.x;
    float d=length(s)-1.+.12*(grain-.5);
    vec3 c=mix(vec3(.039,.022,.011),vec3(.30,.204,.11),bark*bark+.24*grain);
    vec2 cell=q*vec2(21.,30.);
    vec2 lent=fract(cell)-.5+.38*(vec2(hash(floor(cell)),hash(8.+floor(cell)))-.5);
    float pore=length(lent*vec2(.72,1.53))+.11*(grain-.5);
    c=mix(c,vec3(.44,.32,.18)*grain,(1.-smoothstep(.08,.17,pore))*step(.46,hash(floor(cell)+4.)));
    if(d<0.){
        c=vec3(.47,.30,.159)*(.32+grain);
        for(int i=-3;i<=3;i++){
            float j=float(i);
            float f=length(s-vec2(.227*j,-.41+.052*j*j+.052*sin(8.*j)));
            c*=1.-.97*gauss(f/.109);
        }
    }
    c*=1.-.74*gauss(d/.078);
    vec3 n=normalize(vec3(sin(b)+.59*(bark-.5),.65*(grain-.5)+.57*s.y*gauss(d/.12),cos(b)));
    n.xy=rot(.34)*n.xy;
    return light(c,n,.21+.79*smoothstep(.0,.18,-y),.015,0.);
}
vec3 scene(vec2 uv){
    vec2 p=rot(-.34)*(uv*(uCamMode==1?.36:.82))+vec2(.0,uCamMode==1?.49:.308);
    vec3 bg=forest(uv);
    vec3 c=twig(p,bg);
    c=bud(p,yaw,c,0.);
    float az=-.52-yaw;
    vec2 side=rot(.84*sin(az))*(p-vec2(.147*sin(az),-.225));
    side.y/=sqrt(.58+.42*sin(az)*sin(az));
    float shadow=gauss((side.x-.021)/.108)*gauss((side.y-.086)/.15)*float(any(notEqual(c,bg)));
    return bud(side/.262,yaw+.72,c*(1.-.81*shadow),1.);
}
void main(){
    yaw=.49*sin(TAU*fract(uTime/3.)+.78);
    L=normalize(uLightMode==3?vec3(-.56,.56,-.83):uLightMode==2?vec3(.96,.24,.09):vec3(-.82,.73,.55));
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec2 dx=vec2(.46,-.34)/uResolution.y;
    vec3 c=film(.5*(scene(uv+dx)+scene(uv-dx)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
