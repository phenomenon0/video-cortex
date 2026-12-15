#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-06-salt-efflorescence-on-masonry
// Wicking salt on fired brick, with recessed lime joints and granular crystal colonies.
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
uniform int uLightMode, uCamMode;
uniform float uOpen;
// All wall distances in millimetres.

float bell(float v){return exp(-v*v);}
struct Surface {float z; vec3 base; float ao; float mineral; float wet;};
Surface wall(vec2 p){
    float medium=fbm(p*.069);
    float grain=noise(rotate(.53)*p*1.4);
    float fine=noise(rotate(.76)*p*4.7);
    float sand=fbm(rotate(-.89)*p*.51);
    float wash=fbm(p*.016);
    vec2 w=p+vec2(4.*(wash-.5),3.*(fbm(p*.012+13.)-.5))
            +vec2(1.,.8)*(5.*(medium-.5)+2.3*(sand-.5)+.6*(grain-.5));
    float row=floor(w.y/75.);
    w.x+=112.5*mod(row,2.)+14.*hash(vec2(row,22.));
    vec2 size=vec2(225,75), id=floor(w/size), t=mod(w,size)-size*.5;
    float kiln=hash(id), hard=hash(id+9.);
    vec2 a=abs(t)-size*.5+vec2(10.+2.*hard,10.);
    float loss=smoothstep(.53,.82,fbm(p*.124+16.));
    float edge=5.-length(max(a,0.))-min(0.,max(a.x,a.y))-loss*(3.+6.*hard);
    float brick=smoothstep(-.5,.65,edge);
    float lift=smoothstep(-1.3,3.8,edge);
    float contact=bell((edge+.5)/1.4);
    float lamina=fbm(p*vec2(.036,.29)+.9*medium);
    float pit=smoothstep(.715,.98,noise(rotate(.67)*(p*vec2(.61,.84))+vec2(sand,medium))+.19*(grain-.5)+.22*(wash-.5));
    float stone=smoothstep(.57,.76,sand);
    float z=mix(.77*(sand-.5)+.21*stone+2.*(medium-.5),
        4.+3.*hard+4.*(wash-.5)+1.6*(medium-.5)+.70*(lamina-.5)-.42*pit-.84*loss+.39*(sand-.5),lift)
        -.95*contact+.16*(grain-.5)+.064*(fine-.5);
    vec3 clay=mix(vec3(.116,.034,.025),vec3(.32,.108,.056),kiln);
    clay*=max(.25,.95+.95*(wash-.5)+.92*(medium-.5)+.56*(lamina-.5)-.38*pit+.45*(sand-.5));
    vec3 lime=vec3(.32,.287,.233)*(.43+.86*medium+.41*stone+.27*(grain-.5));
    vec3 base=mix(lime,clay,brick);
    // Capillary supply follows bed and head joints into the more porous bricks.
    float feed=exp(-max(0.,edge)*.079);
    float vein=fbm(p*vec2(.028,.011)+wash*1.7);
    float tide=-20.-.1*p.x+76.*bell((p.x-55.)/86.)+106.*(fbm(p*vec2(.009,.004))-.5)
              +16.*feed+52.*(wash-.5)+38.*(vein-.5);
    float depth=tide-p.y;
    float wet=smoothstep(-24.,36.,depth+26.*(medium-.5));
    float supply=fbm(p*.021+73.);
    float island=fbm(rotate(.72)*p*.082+vec2(wash*4.,medium*1.3));
    float evap=bell((depth-5.)/30.)*(.52+.77*supply)+.26*bell((depth-30.)/37.);
    float load=evap*.61+.25*feed+.081*wet+.52*(medium-.5)+1.04*(island-.5)+.38*(sand-.5)+.15*(grain-.5)+.55*(vein-.5);
    float bloom=smoothstep(.34,.86,load);
    float tufts=fbm(rotate(.65)*p*.32+vec2(2.*sand,medium));
    float crust=smoothstep(.58,1.09,load+.34*(tufts-.5));
    // Raised aggregates above the powder film, collecting around open pores.
    float nodule=smoothstep(.39,.74,tufts+.22*(island-.5)+.11*(grain-.5));
    z+=.13*bloom+crust*(.38+.66*nodule+.14*grain+.088*fine);
    base*=mix(vec3(1),vec3(.46,.42,.42),wet);
    base=mix(base,vec3(.84,.816,.74)*(.72+.21*nodule+.23*grain+.13*fine),.78*bloom+.22*crust);
    float ao=(.62+.38*lift)*(1.-.41*contact)*(1.-.34*pit*brick)*(1.-.24*loss*lift);
    return Surface(z,base,ao,crust,wet);
}
// ACES approximation by Krzysztof Narkowicz.
vec3 film(vec3 c){return pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));}
void main(){
    float px=(uCamMode==1?118.:314.)/max(1.,uResolution.y);
    vec2 p=rotate(.052)*(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(97.,20.):vec2(60.,17.));
    Surface s=wall(p);
    float e=max(.11,px*.65);
    vec3 N=normalize(vec3(wall(p-vec2(e,0)).z-wall(p+vec2(e,0)).z,wall(p-vec2(0,e)).z-wall(p+vec2(0,e)).z,2.*e));
    float phase=6.2831853*fract(uTime/3.);
    vec3 lamp=vec3(320.*cos(phase),175.+90.*sin(phase),172.+72.*sin(phase));
    if(uLightMode==2)lamp.z=65.;
    if(uLightMode==3)lamp.y=-300.;
    vec3 L=normalize(lamp-vec3(.63*p,s.z));
    float vis=1.;
    for(int j=1;j<=8;j++){
        float d=.28*float(j*j);
        float gap=s.z+d*L.z-wall(p+d*L.xy).z;
        vis=min(vis,smoothstep(-.32*d,.24*d,gap+.34));
    }
    float key=max(dot(N,L),0.)*vis;
    vec3 H=normalize(L+vec3(0,0,1));
    float shine=pow(max(0.,dot(N,H)),60.)*(.009+.023*s.wet+.22*s.mineral);
    vec3 fill=vec3(.215,.252,.32)*s.ao*(.87+.13*N.y);
    fill+=vec3(.082)*s.mineral*s.ao;
    vec3 col=film(s.base*fill+(s.base+shine)*key*vec3(1.46,1.27,1.06)*s.ao);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
