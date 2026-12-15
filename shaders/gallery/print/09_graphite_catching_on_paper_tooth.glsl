#version 300 es
// Graphite catching on paper tooth
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-09-graphite-catching-on-paper-tooth
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hashCell(ivec2 p) {
    uint h = uint(p.x)*2246822519u + uint(p.y)*3266489917u + 1597334677u;
    h ^= h >> 16u;
    h *= 2246822519u;
    return float(h ^ (h >> 13u)) / 4294967295.;
}

float noise2(vec2 p) {
    ivec2 i=ivec2(floor(p));
    vec2 f=fract(p);
    f *= f*(3.-2.*f);
    return mix(mix(hashCell(i),hashCell(i+ivec2(1,0)),f.x),
               mix(hashCell(i+ivec2(0,1)),hashCell(i+ivec2(1)),f.x),f.y);
}

float cloud(vec2 p) {
    float n=0., weight=.53;
    for(int i=0;i<5;i++) {
        n+=weight*noise2(p);
        p=mat2(1.67,1.21,-1.21,1.67)*p+vec2(5.1,7.6);
        weight*=.48;
    }
    return n;
}

float inside(float d) {
    float w=max(.0001,.65*fwidth(d));
    return 1.-smoothstep(-w,w,d);
}

vec2 coord() {
    return (gl_FragCoord.xy-.5*uResolution)/min(uResolution.x,uResolution.y);
}

mat2 rotate(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}

uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
float sq(float x){return x*x;}
float sat(float a){return clamp(a,0.,1.);}
float bell(float a){return exp(-a*a);}
float strands(vec2 p) {
    vec2 q=p*82.;
    ivec2 cell=ivec2(floor(q));
    float fiber=0.;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        ivec2 id=cell+ivec2(x,y);
        vec2 v=q-vec2(id)-vec2(hashCell(id),hashCell(id+19));
        float angle=6.28*hashCell(id+53);
        vec2 local=rotate(angle)*v;
        local.y+=.16*local.x*local.x;
        float d=length(vec2(max(abs(local.x)-.46,0.),local.y));
        fiber=max(fiber,(1.-smoothstep(.012,.061,d))*(.2+.8*hashCell(id+73)));
    }
    return fiber;
}

float grain,px;
vec2 lamp;

// Sum finite pencil tracks in the neighborhood of an oblique section.
// Each track has independent runout, pressure and an offset within its lane.
float strokes(vec2 uv,float gap,float seed){
    float sum=0.;
    float lane=floor(uv.y/gap);
    for(int i=-1;i<=1;i++){
        float k=lane+float(i)+seed;
        vec2 r=vec2(noise2(vec2(k,17.)),noise2(vec2(42.,k)));
        float s=uv.x;
        float y=(uv.y/gap-lane-float(i)-.5)+.78*(r.x-.5)
             +.54*(noise2(vec2(s*17.,k))-.5)+.44*sin(s*19.+k*47.);
        float load=noise2(vec2(s*8.,k+71.));
        float width=.095+.24*r.y+.09*load;
        float w=sqrt(width*width+sq(.46*px/gap));
        sum+=(1.-smoothstep(.83,.99,abs(uv.y/gap-lane-float(i)-.5)))*bell(y/w)*width/w*(.14+1.48*load)*smoothstep(.1,.5,noise2(vec2(s*5.,k+34.)));
    }
    return sum;
}
float line(float d,float w){return bell(d/max(w,.64*px));}
float sketch(vec2 p){
    vec2 q=p-vec2(-.123,-.022);
    float x=q.x,y=q.y;
    float h=(y+.31)/.602;
    float axis=.113*smoothstep(.07,.94,h)-.034+.009*sin(9.*h);
    float radius=.256-.132*smoothstep(.35,.84,h)+.014*bell((h-.91)/.11);
    float a=(x-axis)/radius;
    float b=2.*h-1.+.032*sin(6.*a+1.)*smoothstep(.6,1.,h)
             -.047*bell(a/.29)*smoothstep(.6,.93,h)+.018*cos(a*7.)*(1.-smoothstep(.0,.25,h));
    float chatter=(cloud(p*53.)-.5)*.032+.009*(grain-.5);
    float d=length(vec2(a,b))-1.+chatter;
    float z=sqrt(max(0.,1.-a*a-b*b));
    float slope=1.5*bell((h-.59)/.20);
    vec3 n=normalize(vec3(a,b+.32*slope-.19*a,z+.015));
    float key=dot(n,normalize(vec3(-.79,.54,.60)));
    float core=bell((key+.18)/.30);
    float tone=.09+.65*(1.-smoothstep(-.31,.94,key))+.21*core
        +.38*bell((y+.297)/.054)+.30*bell((d+.043)/.041)*smoothstep(-.2,.6,a);
    tone-=.118*bell((a+.49)/.22)*bell((h-.54)/.17);
    tone+=.05+.31*(cloud(q*14.)-.5);
    vec2 bend=q+vec2(.021*sin(y*12.)+.007*cloud(q*16.),.046*a*a+.009*sin(x*18.));
    float marks=strokes(rotate(-.88)*bend,.0058,127.);
    float crossh=strokes(rotate(.46)*(bend+vec2(.0,.026*sin(17.*x))),.0047,301.);
    float fill=strokes(rotate(-.24)*bend,.0033,650.);
    float ink=max(.0,tone)*(.42+1.78*marks+smoothstep(.15,.61,tone)*1.42*crossh+1.14*fill*tone+.44*tone);
    float edge=line(d,.009)*(.40+tone*1.2)+line(d-.022*sin(y*36.+a),.005)*.37;
    float fruit=ink*(1.-smoothstep(-.03,.012,d))+edge;
    float foot=y+.315+.075*x;
    float shade=bell((x-.145)/.235)*bell(foot/.044);
    float ground=shade*(.24+1.17*strokes(vec2(x,foot+.005*sin(x*14.)),.004,88.)+.88*strokes(vec2(x,foot+.026*x+.053*x*x),.003,38.))
        +2.8*bell((x+.017)/.139)*bell((foot+.001)/.009);
    float result=max(fruit,ground);
    {
        // Stem emerges from the recessed crown and carries a folded leaf.
        float t=y-.271;
        float sx=x-.082-.42*t-2.2*t*t;
        float stem=inside(abs(sx)-(.009+.002*cos(t*49.)+.002*grain))
             *inside(max(-t-.006,t-.115+.58*sx));
        result=max(result,stem*(0.6+1.24*smoothstep(-.005,.004,sx)+.63*noise2(q*vec2(580,23))));
        result+=1.35*bell((sx+.002)/.029)*bell(t/.009);
        float u=(.124-x)/.304;
        float v=y-.336-.066*sin(3.62*u)+.011*u;
        float w=.052*pow(max(0.,sin(3.141593*sat(u))),1.17)*(.95+.16*sin(9.*u))+.003*(grain-.5);
        float vein=v+.003*sin(u*8.);
        float ribs=strokes(vec2(v,x-.84*abs(v)-5.*v*v),.007,456.);
        float secondary=x-.84*abs(v)-5.*v*v;
        float network=line(sin(secondary*104.+sin(secondary*57.)),.13);
        float leaf=(.37+.62*(1.-smoothstep(-.003,.003,v))+1.26*ribs+.29*sin(u*14.))
                   *(1.-.93*line(vein,.0016))*(1.-.69*network);
        result=max(result,(leaf*inside(abs(v)-w+.0015*(grain-.5))+.54*line(abs(v)-w,.001))*inside(max(-u,u-1.)));
    }
    return result;
}

vec3 pencil(vec2 p,vec3 paper,vec2 tip){
    vec2 q=rotate(.244)*(p-tip);
    vec2 l=rotate(.244)*lamp;
    float t=q.x;
    float R=.047;
    float r=min(R,.30*max(t,0.)+.001);
    // Inclination just exceeds the taper. Project elevated sections onto the stock.
    float station=max(0.,t/(1.-.36*l.x));
    float z=.001+.36*station;
    float penumbra=.001+.30*z;
    float shadow=abs(q.y+z*l.y)-min(.044,.30*station+.001);
    paper*=1.-.42*(1.-smoothstep(-penumbra,penumbra,shadow))*smoothstep(-penumbra,penumbra,t);
    paper*=1.-.39*bell(length(q)/.004);
    float angle=asin(clamp(q.y/r,-.999,.999));
    // Intersect a hexagonal prism with the sharpener cone in cross section.
    float ap=.8660254*R;
    float roll=.204;
    float left=R*sin(roll-.5235988),right=R*sin(roll+.5235988);
    float facet=roll+1.04719755*(step(right,q.y)-step(q.y,left));
    float faceHeight=(ap-q.y*sin(facet))/cos(facet);
    float cut=(length(vec2(q.y,faceHeight))-.001)/.30;
    float woodgrain=cloud(q*vec2(34.,687.));
    float lead=inside(t-.043-.002*sin(angle*8.)-.002*woodgrain);
    float paint=inside(cut-t+.002*(woodgrain-.5));
    float sd=max(-t,max(q.y-min(r,R*cos(roll)),-q.y-min(r,R*cos(roll))));
    float diffuse=max(0.,dot(normalize(vec3(-.30,sin(angle),cos(angle))),normalize(vec3(l,1.))));
    vec3 cedar=(vec3(.83,.55,.32)+vec3(.34,.38,.32)*(woodgrain-.46))*(.47+.62*diffuse);
    vec3 point=vec3(.115,.119,.13)+.28*bell((angle-.46)/.31)+.09*woodgrain;
    float reflected=atan(l.y)*.5;
    float glint=bell((facet-reflected)/.24);
    vec3 enamel=vec3(.028,.195,.18)*(.53+.71*cos(facet-.80))+.018*woodgrain;
    enamel+=vec3(.14,.16,.17)*glint*(.88+.17*noise2(q*vec2(11,193)));
    enamel+=.046*bell((q.y-right)/.007)+.036*bell((q.y-left)/.004);
    enamel+=.21*line(q.y-right,.0008)+.067*line(q.y-left,.00066);
    enamel+=.09*line(t-cut,.0017);
    cedar*=.91+.14*noise2(vec2(11.,floor(angle*13.)));
    vec3 body=mix(mix(cedar,point,lead),enamel,paint);
    return mix(paper,body,inside(sd));
}
void main(){
    float phase=6.28318530718*fract(uTime/3.);
    float scale=uCamMode==1?.41:1.;
    px=scale/min(uResolution.x,uResolution.y);
    vec2 p=coord()*scale+(uCamMode==1?vec2(.114,-.223):vec2(0));
    lamp=vec2(-.52+.32*cos(phase),.91+.27*sin(phase));
    if(uLightMode==2)lamp=vec2(-1.8,.47);
    if(uLightMode==3)lamp=vec2(.25,1.5);
    vec2 paper=rotate(.51)*(p+.002*vec2(noise2(p*67.),noise2(p*81.)));
    grain=.36*noise2(paper*vec2(214.,336.))+.30*noise2(p*623.)+.2*noise2(paper*1190.)+.14*cloud(p*70.);
    grain+=.146*(strands(p)-.049);
    vec2 slope=vec2(dFdx(grain),dFdy(grain))*.00144/px;
    vec3 normal=normalize(vec3(-slope,1.));
    float light=dot(normal,normalize(vec3(lamp,1.)));
    float load=sketch(p);
    float x=.186+.094*cos(phase*2.);
    vec2 tip=vec2(x,-.342-.075*(x+.123)+.46*sq(x-.186));
    float track=p.y+.342+.075*(p.x+.123)-.46*sq(p.x-.186);
    load+=line(track,.0016)*smoothstep(.09,.105,p.x)*(1.-smoothstep(.267,.282,p.x))*.84;
    float pickup=smoothstep(.34-.07*load,.70-.07*load,grain);
    float deposit=1.-exp(-load*(.29+1.57*pickup));
    vec3 stock=vec3(.96,.924,.847)*(.846+.175*light+.133*(grain-.5)-.093*dot(p,p));
    float shine=bell((p.x+.13-.40*sin(phase)+.18*p.y+.21*slope.x)/.164);
    vec3 carbon=vec3(.091,.095,.103)+.084*grain+.145*shine*deposit*max(0.,light);
    vec3 c=pencil(p,mix(stock,carbon,deposit),tip);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
