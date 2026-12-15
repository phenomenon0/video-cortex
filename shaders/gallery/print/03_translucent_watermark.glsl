#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-03-translucent-watermark
// Translucent watermark
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash2(vec2 cell) {
    uvec2 v = uvec2(ivec2(floor(cell)));
    uint n = (v.x * 1597334677u) ^ (v.y * 3812015801u);
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n ^ (n >> 13u)) / 4294967296.;
}

float noise2(vec2 p) {
    vec2 cell = floor(p), f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1,0)),f.x),
               mix(hash2(cell+vec2(0,1)),hash2(cell+1.),f.x), f.y);
}

float cloud(vec2 p) {
    return .52*noise2(p)+.27*noise2(p*2.13+5.)+.14*noise2(p*4.37-9.)+.07*noise2(p*9.17);
}

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float segment(vec2 p, vec2 a, vec2 b) {
    vec2 ab=b-a;
    return length(p-a-ab*clamp(dot(p-a,ab)/dot(ab,ab),0.,1.));
}

float cover(float distanceToEdge) {
    float aa=max(fwidth(distanceToEdge)*.65,.0001);
    return 1.-smoothstep(-aa,aa,distanceToEdge);
}

uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
const float TAU=6.283185307;
float bell(float x){return exp(-x*x);}
float paperEdge(vec2 p){
    vec2 d=abs(p)-vec2(1.34,1.01);
    return max(d.x,d.y)+.037*(cloud(p*8.)-.5)+.023*(cloud(p*66.)-.5)+.012*(noise2(p*228.)-.5);
}
// Closed wire outline, tapered stock, flukes and a cable looped through the eye.
float device(vec2 p){
    vec2 q=vec2(abs(p.x),p.y);
    float border=length(q*vec2(1.12,.96))-.637;
    float wire=min(abs(border)-.008,abs(border+.031)-.004);
    vec2 eye=q-vec2(0,.43);
    wire=min(wire,abs(length(eye)-.081)-.011);
    float shank=segment(q,vec2(.018,.351),vec2(.039,-.404));
    float stock=min(segment(q,vec2(0,.286),vec2(.262,.267)),
                    segment(q,vec2(0,.228),vec2(.262,.238)));
    stock=min(stock,segment(q,vec2(.262,.267),vec2(.262,.238)));
    stock=min(stock,segment(q,vec2(.211,.27),vec2(.211,.236)));
    shank=max(shank,min(p.y-.224,.289-p.y));
    float arms=max(abs(length(q-vec2(0,.022))-.427),q.y+.153);
    vec2 tip=vec2(.413,-.092),a=vec2(.279,-.194),b=vec2(.405,-.256);
    float barb=min(segment(q,tip,a),segment(q,tip,b));
    barb=min(barb,min(segment(q,a,vec2(.36,-.192)),segment(q,b,vec2(.36,-.192))));
    wire=min(wire,min(min(stock,shank),min(arms,barb))-.0085);
    // Cable centreline sampled along quadratic bends. Break the rear turn at the shaft.
    float cable=1.;
    vec2 start=vec2(.03,.406);
    for(int i=0;i<4;i++){
        vec2 control=i==0?vec2(-.275,.415):i==1?vec2(.314,.09):i==2?vec2(-.406,-.12):vec2(.254,-.457);
        vec2 end=i==0?vec2(.057,.221):i==1?vec2(-.05,-.012):i==2?vec2(-.026,-.29):vec2(-.055,-.523);
        vec2 prev=start;
        for(int j=1;j<=9;j++){
            float t=float(j)/9.;
            vec2 pt=mix(mix(start,control,t),mix(control,end,t),t);
            cable=min(cable,segment(p,prev,pt));
            prev=pt;
        }
        start=end;
    }
    if(p.y<.08 && p.y>-.09)cable=max(cable,.049-q.x);
    return min(wire,cable-.007);
}
// Thin curled fibre bundles. Cell support never extends beyond neighbouring centres.
float pulp(vec2 p){
    float h=0.;
    for(int i=0;i<4;i++){
        vec2 q=rot(.83*float(i))*p*(23.+6.*float(i))+float(i)*3.93;
        vec2 cell=floor(q-.5);
        for(int j=0;j<4;j++){
            vec2 id=cell+vec2(j%2,j/2);
            float r=hash2(id),s=hash2(id+21.);
            vec2 d=rot(TAU*hash2(id+9.))*(q-id-vec2(r,s));
            float x=d.x/(.21+.25*s);
            float y=d.y-.037*sin(3.*x+6.*r);
            h+=(hash2(id+45.)-.39)*bell(y/(.019+.023*r))*max(0.,1.-x*x);
        }
    }
    return h;
}
float relief(vec2 p){
    return .024+.035*bell((p.x+.73-.15*p.y)/.31)+.014*sin(p.y*4.+p.x*2.)+.035*p.y*p.y;
}
vec2 sheet(vec2 p,float pix){
    float formation=cloud(p*9.+.62*cloud(p*18.))-.5;
    float clump=cloud(rot(.66)*p*56.)-.5;
    float grain=(noise2(p*315.)-.5)*clamp(.003/pix,.28,1.);
    float fibre=pulp(p+.007*vec2(formation,clump));
    vec2 w=p+.009*vec2(formation,cloud(p*11.+8.)-.5)+.0038*clump+.0019*grain;
    float row=(w.y+.008*w.x+.002*sin(8.*w.x))*36.;
    float lane=(w.x+.006*sin(4.*w.y)+.123)*2.53;
    float laid=bell((fract(row+.5)-.5)/(.108+pix*14.));
    float chain=bell((fract(lane+.5)-.5)/.022);
    float stitch=chain*(.5+.5*cos(row*3.141593));
    vec2 mark=w+vec2(.125,-.015);
    float d=length(mark)<.74?device(mark):1.;
    float thin=1.-smoothstep(-.006-pix,.006+pix,d+.002*fibre);
    float ridge=bell((d-.012)/.006);
    float mass=1.39+.69*formation+.49*clump+.22*grain+.39*fibre
              -.125*laid-.195*chain+.085*stitch-.718*thin+.075*ridge;
    float tooth=.24*grain+.23*clump+.23*fibre+.12*formation-.04*laid-.055*thin;
    return vec2(max(.24,mass),tooth);
}
void main(){
    vec2 res=max(uResolution,vec2(1));
    float scale=2./min(res.y,res.x*.81);
    vec2 screen=(gl_FragCoord.xy-.5*res)*scale;
    bool macro=uCamMode==1;
    float zoom=macro?.39:1.;
    vec2 plane=screen*zoom;
    vec2 offset=macro?vec2(-.12,.175):vec2(-.056,.0);
    vec2 p=vec2(0);
    float h=0.;
    for(int i=0;i<4;i++){
        p=rot(.31)*vec2(plane.x*(1.-h*.19),plane.y*1.09-h*.44)/(1.-.081*plane.y)+offset;
        h=relief(p);
    }
    float pix=scale*zoom;
    vec2 N=normalize(vec2(.76,-.65));
    float crease=dot(p,N)-1.115;
    vec2 back=p-2.*N*crease;
    float e=paperEdge(p),f=paperEdge(back);
    float base=cover(max(e,crease));
    float flap=cover(max(f,crease));
    vec2 stock=sheet(p,pix);
    vec2 turn=flap>0.?sheet(back,pix):vec2(0);
    float lift=1.-exp(min(0.,crease*9.));
    float shadow=lift*exp(-max(0.,f)*66./(.3+lift));
    float t=TAU*fract(uTime/3.)-2.5132741;
    vec2 lamp=vec2(-.13+.94*sin(t),-.29+.34*cos(t));
    vec2 beam=(p-lamp)*vec2(1.03,.89);
    float power=exp(-1.66*dot(beam,beam));
    float fill=1.;
    if(uLightMode==2){power*=.19;fill=1.65;}
    if(uLightMode==3){power=.54+.76*power;fill=.32;}
    vec3 glass=vec3(.009,.021,.033)+vec3(.47,.51,.48)*power;
    glass*=1.-.43*exp(-max(0.,max(e,crease))*26.);
    float weight=1.-.23*smoothstep(-.035,.003,e);
    float tau=stock.x*weight+flap*turn.x*(1.-.23*smoothstep(-.035,.003,f));
    float front=mix(stock.y,turn.y,flap);
    vec2 slope=vec2(relief(p+vec2(.002,0))-h,relief(p+vec2(0,.002))-h)*500.;
    float diffuse=1.+dot(slope,vec2(.91,-.64))+front*(uLightMode==2?1.23:.78);
    diffuse*=1.-.68*shadow*(1.-flap)+ .16*flap*lift;
    diffuse+=.83*bell((crease+.006)/.008)-.21*bell((crease+.024)/.016);
    vec3 bounce=vec3(.089,.081,.069)*fill*max(.12,diffuse);
    vec3 through=(.05+power*1.91)*(1.-.21*shadow*(1.-flap))*exp(-tau*vec3(1.13,1.48,2.06));
    vec3 col=mix(glass,bounce+through,base);
    // Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
    col=(col*(2.51*col+.03))/(col*(2.43*col+.59)+.14);
    col=pow(max(col,vec3(0)),vec3(.454545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
