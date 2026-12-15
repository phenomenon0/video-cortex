#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-13-clay-roof-tiles
// Mission clay roof | tapered cover shells over concave pans, seen at the open eave.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode;
uniform int uLightMode;
out vec4 fragColor;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float bevel(float a,float b,float r){
    vec2 q=vec2(a,b)+r;
    return min(max(q.x,q.y),0.)+length(max(q,0.))-r;
}
// x along the eave, y uphill, z above the deck. One unit per water channel.
vec4 roof(vec3 p){
    float board=bevel(p.z+.06276,.115-p.y,.012);
    vec4 best=vec4(max(board,-.29-p.z),3.,0.,0.);
    float wall=max(.31-p.y-.42*(p.z+.29),p.z+.29);
    if(wall<best.x)best=vec4(wall,4.,0.,0.);
    // Small common departures from the setting line preserve nesting.
    p.x+=.009*sin(p.y*3.2+p.x*1.71)+.004*sin(7.1*p.x-4.6*p.y);
    p.y+=.006*sin(19.*p.x+3.7*p.y)+.002*sin(51.*p.x+5.*p.z);
    float x=fract(p.x+.5)-.5,pan=.5-abs(x);
    float z=p.z-.169-.006*sin(p.x*6.+p.y*3.)-.003*sin(13.*p.x+7.*p.y);
    float rc=length(vec2(x,max(z,0.)));
    float rp=length(vec2(pan,p.z-.367));
    float row=max(0.,floor(p.y+.5));
    float seat=10.;
    float bed=10.;
    vec4 cover=vec4(10.);
    for(int i=0;i<2;i++){
        float k=row-float(i);
        if(k<0.)break;
        float a=rnd(vec2(floor(p.x+.5),k));
        float b=rnd(vec2(floor(p.x),k+13.));
        float y=p.y-k-.047*(a-.5);
        float v=p.y-k+.072-.03*(b-.5);
        float endC=max(-y,y-1.245);
        float endP=max(-v,v-1.245);
        float d=bevel(abs(rc-(.31-.048*y))-.022,endC,.008);
        if(d<cover.x)cover=vec4(d,1.,a,y);
        float basin=rp-(.326+.048*v);
        bed=min(bed,max(.044-basin,abs(v-.72)-.105));
        seat=min(seat,max(.326+.048*v-length(vec2(min(pan,.287),min(0.,p.z-.367))),endP));
        d=bevel(abs(basin-.022)-.022,max(endP,max(pan-.287,p.z-.367)),.006);
        if(d<best.x)best=vec4(d,2.,b,v);
    }
    // Narrow bearing strip on the timber deck, trimmed to the pan underside.
    float support=max(max(pan-.085,.118-p.y),max(-.064-p.z,bed));
    if(support<best.x)best=vec4(support,3.,0.,0.);
    cover.x=max(cover.x,max(-seat,.022-p.z));
    return cover.x<best.x?cover:best;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00045,-.00045);
    return normalize(e.xyy*roof(p+e.xyy).x+e.yyx*roof(p+e.yyx).x+
                     e.yxy*roof(p+e.yxy).x+e.xxx*roof(p+e.xxx).x);
}
float sun(vec3 p,vec3 l){
    float t=.006,s=1.;
    for(int i=0;i<42;i++){
        if(p.z+t*l.z>.51)break;
        float h=roof(p+t*l).x;
        s=min(s,14.*h/t);
        if(s<.002)return 0.;
        t+=max(.003,h*.83);
    }
    return s;
}
vec3 shade(vec3 p,vec3 n,vec3 eye,vec4 h){
    vec3 l=normalize(vec3(-.81,-.19,.94));
    if(uLightMode==2)l=normalize(vec3(.88,-.45,.32));
    if(uLightMode==3)l=normalize(vec3(.27,1.,.44));
    float ao=1.;
    for(int i=1;i<=5;i++){
        float t=.012*float(i*i);
        ao-=.177*max(0.,1.-roof(p+t*n).x/t);
    }
    float shadow=sun(p+.002*n,l);
    float x=fract(p.x+.5)-.5;
    float arc=h.y==1.?atan(x,p.z-.169)*.30:atan(fract(p.x)-.5,.367-p.z)*.36;
    float radial=h.y==1.?length(vec2(x,p.z-.169)):length(vec2(fract(p.x)-.5,.367-p.z));
    vec2 q=vec2(arc,h.w+radial*.84)+h.z*13.;
    float kiln=fb(q*3.8),wash=fb(q*vec2(13.,4.)+kiln);
    float grit=noiseAt(q*216.),dust=fb(q*55.);
    float firing=clamp(.72*h.z+.65*kiln-.19,0.,1.);
    vec3 base=mix(vec3(.24,.047,.022),vec3(.65,.203,.069),firing);
    float bloom=smoothstep(.58,.78,.48*wash+.28*kiln+.24*dust+.09*(grit-.5));
    float damp=1.-smoothstep(.0,.12,1.-h.w);
    float stain=fb(q*vec2(6.,2.6)+.56*wash);
    float soot=smoothstep(.42,.81,stain+.19*damp+.29*(dust-.5)+.14*(grit-.5));
    base=mix(base,vec3(.103,.054,.035),.72*soot);
    base*=1.-.32*damp;
    float pore=smoothstep(.805,.96,noiseAt(q*92.)+.15*(grit-.5));
    base*=1.-.37*pore;
    base+=vec3(.091,.064,.041)*smoothstep(.85,.98,grit);
    base=mix(base,vec3(.54,.36,.245),bloom*.61);
    base*=.43+.51*dust+.29*grit+.24*wash;
    if(h.y==3.)base=vec3(.195,.101,.055)*(.29+fb(vec2(p.x*4.,(p.z+p.y)*84.+fb(p.xy*11.)*3.)));
    if(h.y>2.5)q=p.xz+p.y*vec2(.28,.78);
    if(h.y==4.)base=vec3(.76,.67,.52)*(.72+.51*fb(q*81.));
    vec3 micro=vec3(dust,grit,noiseAt(q*91.))-.5;
    vec3 ns=normalize(n+micro*.31);
    float direct=max(0.,dot(ns,l))*shadow;
    if(h.y<2.5){
        float contact=1.-smoothstep(.008,.13,abs(h.w-1.));
        if(h.y==2.)contact=max(contact,smoothstep(.165,.25,abs(fract(p.x)-.5)));
        ao*=1.-.48*contact;
        direct*=1.-.32*contact;
    }
    float sky=.5+.5*n.z;
    float cavity=h.y==1.?mix(.18,1.,smoothstep(-.23,-.01,dot(n.xz,vec2(x,p.z-.169)))):1.;
    vec3 indirect=mix(vec3(.24,.128,.082),vec3(.185,.23,.31),sky)*ao*ao*cavity;
    vec3 color=base*(indirect+direct*vec3(1.18,1.05,.96));
    color+=.036*direct*pow(max(0.,dot(ns,normalize(l+eye))),12.);
    return color;
}
// Narkowicz filmic fit
vec3 film(vec3 c){
    c=max(c,vec3(.0018));
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 uv){
    float phase=6.2831853*fract(uTime/3.);
    bool closeup=uCamMode==1;
    float a=-.165+.16*cos(phase),b=.67+.105*sin(phase);
    vec3 eye=vec3(sin(a)*cos(b),-cos(a)*cos(b),sin(b));
    vec3 right=vec3(cos(a),sin(a),0.);
    vec3 up=cross(eye,right);
    vec3 target=closeup?vec3(.085,.48-.065*sin(phase),.19):vec3(.13,1.66-.17*sin(phase),.17);
    vec3 ro=target+eye*(closeup?3.6:8.6);
    uv=rot(.068)*uv;
    vec3 rd=normalize(-eye+.424*(right*uv.x+up*uv.y));
    vec3 p=ro+rd*((.51-ro.z)/rd.z);
    vec4 h;
    for(int i=0;i<112;i++){
        h=roof(p);
        if(h.x<.00025)break;
        p+=rd*(h.x*.83);
    }
    return film(shade(p,normalAt(p),-rd,h)*.86);
}
void main(){
    vec2 uv=screen(),o=vec2(.24,-.19)/max(1.,min(uResolution.x,uResolution.y));
    vec3 c=.5*(render(uv+o)+render(uv-o));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
