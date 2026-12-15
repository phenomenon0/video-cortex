#version 300 es
// Watercolor backrun bloom
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-08-watercolor-backrun-bloom
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode, uLightMode;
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

vec2 coord() {
    return (gl_FragCoord.xy-.5*uResolution)/min(uResolution.x,uResolution.y);
}

mat2 rotate(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}

float pulpHeight(vec2 p) {
    vec2 warp=vec2(noise2(p*45.),noise2(p*43.+4.))*.007;
    vec2 q=rotate(.51)*(p+warp);
    float pits=noise2(q*vec2(148.,213.));
    float hills=cloud((p+warp)*63.);
    return .49*hills+.31*pits+.20*noise2(q*vec2(326.,558.));
}

float strands(vec2 p) {
    vec2 q=p*112.;
    ivec2 cell=ivec2(floor(q));
    float fiber=0.;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        ivec2 id=cell+ivec2(x,y);
        vec2 v=q-vec2(id)-vec2(hashCell(id),hashCell(id+19));
        float angle=6.28*hashCell(id+53);
        vec2 local=rotate(angle)*v;
        local.y+=.16*local.x*local.x;
        float d=length(vec2(max(abs(local.x)-.46,0.),local.y));
        fiber=max(fiber,(1.-smoothstep(.018,.083,d))*(.2+.8*hashCell(id+73)));
    }
    return fiber;
}

vec3 stock(vec2 p,vec3 base,float roughness,float h,float f) {

    float relief=h+.048*f;
    vec2 slope=vec2(dFdx(relief),dFdy(relief))*min(uResolution.x,uResolution.y)*.0029*(uCamMode==1?2.5:1.);
    vec3 n=normalize(vec3(-slope*roughness,1.));
    float light=dot(n,normalize(vec3(-.72,.55,.83)));
    float shade=.65+.46*light+.08*(h-.46)+.016*f;
    return base*(shade-.55*max(0.,shade-.982));
}

float sq(float a){return a*a;}
float ridge(float a,float w){return exp(-abs(a)/w);}
vec2 eddy(vec2 p){return vec2(cloud(p),cloud(p+43.23))-.5;}
// Arrival from a wet brush touch. Longitudinal correlation along the
// flow allows a fast channel to seed successively finer tributaries.
float travel(vec2 p,vec2 origin,vec2 stretch,float seed){
    vec2 v=(p-origin)*stretch;
    float r=length(v);
    vec2 n=v/max(r,.008);
    vec2 a=n+seed;
    float advance=.78*(cloud(a*2.4)-.5);
    advance+=.41*(cloud(a*9.+r*3.)-.5);
    advance+=.19*(cloud(a*26.+r*6.)-.5);
    return r*(1.-advance);
}
float merge(float x,float y,float k){
    return min(x,y)-.25*k*sq(max(0.,1.-abs(x-y)/k));
}
float transport(float front,float pool,float mobile,float sediment,float lift){
    float wet=1.-smoothstep(-.025,.004,front);
    float bank=ridge(front,.003+.007*pool);
    float halo=ridge(front+.019+.047*(mobile-.5),.013);
    return bank*(.21+mobile)+halo*(.18+.55*sediment)-wet*lift;
}
void main(){
    float zoom=uCamMode==1?2.5:1.;
    vec2 p=coord()/zoom+(uCamMode==1?vec2(-.17,.173):vec2(0));
    float h=pulpHeight(p), fiber=strands(p);
    vec2 q=rotate(-.37)*p;
    vec2 w=q+.19*eddy(q*4.1)+.062*eddy(q*15.)+.014*eddy(q*63.);
    float fine=cloud(p*102.)-.5;
    float grit=noise2(rotate(.7)*p*606.)-.5;
    float tooth=(.5-h)*1.6+.35*grit-.12*fiber;
    float rag=.006*fine-.003*tooth;
    // Two overlapping transparent passes of the brush.
    float d=abs(w.y+.04*sin(w.x*6.))-.368+.078*w.x+rag;
    float under=1.-smoothstep(-.006,.002,d);
    float pool=cloud(w*4.7+12.);
    float pink=cloud(w*3.4+3.);
    float wash=under*(.16+1.14*pool+.27*tooth+.64*ridge(d+.003,.003));
    float second=w.y-.23+.18*w.x+.10*sin(4.*w.x)+rag;
    float lower=-q.y-.407-.18*q.x+.105*(cloud(q*9.)-.5)+rag;
    float violet=(1.-smoothstep(-.015,.003,lower))*(1.-smoothstep(-.09,.018,second))*(.16+.98*pink+.23*tooth+.29*ridge(second+.008,.008)+.52*ridge(lower+.007,.004));
    float phase=fract(uTime/3.);
    float growth=sin(1.57079633*smoothstep(0.,.73,phase));
    float reveal=1.-smoothstep(.74,1.,phase);
    float a=travel(w,vec2(-.16,.017),vec2(.94,1.13),1.3);
    float b=travel(w,vec2(.218,-.059),vec2(1.01,1.49),8.2);
    float t=merge(a,b+.046,.037)+rag;
    float start=.076;
    float front=t-mix(start,.275,growth);
    float mobile=cloud(w*10.+7.);
    // Coarser particles lodge in the valleys, some survive the second flood.
    float sediment=smoothstep(.46,.88,.49+tooth+.14*fine);
    float stain=cloud(w*6.2+3.9);
    float lift=min(.982,1.115-.49*stain-(.04+.09*mobile)*sediment);
    float junction=ridge(a-b-.046,.015)*smoothstep(.18,.25,t);
    float arrest=ridge(t+.073*(stain-.5)-.194,.008)*smoothstep(.3,.7,mobile);
    lift-=.32*junction+.62*arrest;
    float coverage=1.-smoothstep(-.04,.0,d);
    // Dissolve back to the original touches without reversing the flow.
    float initial=transport(t-start,pool,mobile,sediment,lift);
    float current=transport(front,pool,mobile,sediment,lift);
    float load=1.+coverage*mix(initial,current,reveal);
    vec3 rose=mix(vec3(.048,1.06,1.41),vec3(.35,1.54,.91),smoothstep(.22,.8,pink+.35*w.x));
    vec3 lake=mix(vec3(.65,1.04,.36),vec3(1.66,1.06,.48),smoothstep(.23,.67,pool-.42*w.y+.31*w.x));
    vec3 od=rose*wash*load+lake*violet*(.078+.922*load);
    vec3 paper=stock(p,vec3(.952,.927,.878),uLightMode==2?1.6:.83,h,fiber);
    vec3 c=paper*exp(-max(od,vec3(0.))*(uLightMode==3?.76:1.));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
